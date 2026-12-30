#import "jit.h"

#import <Security/Security.h>
#import <UIKit/UIKit.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <dns_sd.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <mach-o/dyld.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include <algorithm>
#include <list>

#import "local.h"

extern "C" int csops(pid_t pid, unsigned int ops, void* data, size_t size);
extern "C" uint32_t dyld_get_active_platform(void);

namespace jit {
namespace {
NSBundle* Helper() {
  NSURL* url = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"JITHelper.appex"];
  return url ? [NSBundle bundleWithURL:url] : nil;
}
}  // namespace

Support GetSupport() {
#if TARGET_OS_SIMULATOR
  return Support::kSimulator;
#else
  if (NSProcessInfo.processInfo.isiOSAppOnMac || dyld_get_active_platform() == PLATFORM_MACCATALYST) return Support::kMac;
  if (@available(iOS 27.0, *)) return Helper().bundleIdentifier ? Support::kBuiltIn : Support::kNoHelper;
  return Support::kOldSystem;
#endif
}

bool Attached() {
  uint32_t flags = 0;
  kinfo_proc info = {};
  size_t size = sizeof info;
  int name[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
  return csops(getpid(), 0 /* CS_OPS_STATUS */, &flags, sizeof flags) == 0 && (flags & 0x10000000 /* CS_DEBUGGED */) &&
         sysctl(name, 4, &info, &size, nullptr, 0) == 0 && (info.kp_proc.p_flag & P_TRACED);
}

// MARK: Pairing file

namespace {
NSDictionary* PairingItem(NSDictionary* more) {
  NSMutableDictionary* item = [@{
    (id)kSecClass : (id)kSecClassGenericPassword,
    (id)kSecAttrService : @"com.portlibrary.tlou.jit",
    (id)kSecAttrAccount : @"pairing",
  } mutableCopy];
  [item addEntriesFromDictionary:more];
  return item;
}
}  // namespace

NSData* Pairing() {
  CFTypeRef data = nullptr;
  const OSStatus status = SecItemCopyMatching((CFDictionaryRef)PairingItem(@{(id)kSecReturnData : @YES}), &data);
  return status == errSecSuccess ? CFBridgingRelease(data) : nil;
}

bool SavePairing(NSData* file) {
  const OSStatus removed = SecItemDelete((CFDictionaryRef)PairingItem(@{}));
  if (!file) return removed == errSecSuccess || removed == errSecItemNotFound;
  return SecItemAdd((CFDictionaryRef)PairingItem(@{
    (id)kSecValueData : file,
    (id)kSecAttrAccessible : (id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
  }), nullptr) == errSecSuccess;
}

// MARK: Loopback

namespace {
struct Socket {
  int fd = -1;
  explicit Socket(int type) : fd(socket(AF_INET, type, 0)) {}
  ~Socket() { if (fd >= 0) close(fd); }
  Socket(const Socket&) = delete;
};

bool Wait(int fd, short events, int milliseconds) {
  pollfd p = {fd, events, 0};
  return poll(&p, 1, milliseconds) > 0;
}

sockaddr_in LocalAddress(int fd) {
  sockaddr_in address = {};
  socklen_t size = sizeof address;
  getsockname(fd, (sockaddr*)&address, &size);
  return address;
}

// Whether traffic to this address leaves through a VPN. Connecting UDP sends nothing.
bool LeavesByVPN(const sockaddr_in& to) {
  Socket probe(SOCK_DGRAM);
  if (connect(probe.fd, (const sockaddr*)&to, sizeof to) != 0) return false;
  const in_addr_t from = LocalAddress(probe.fd).sin_addr.s_addr;
  ifaddrs* all = nullptr;
  if (getifaddrs(&all) != 0) return false;
  bool vpn = false;
  for (const ifaddrs* i = all; i && !vpn; i = i->ifa_next) {
    if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || ((const sockaddr_in*)i->ifa_addr)->sin_addr.s_addr != from) continue;
    for (const char* kind : {"utun", "ipsec", "ppp"}) vpn |= strncmp(i->ifa_name, kind, strlen(kind)) == 0;
  }
  freeifaddrs(all);
  return vpn;
}

bool Connect(int fd, sockaddr_in to, uint16_t port, int milliseconds) {
  to.sin_port = htons(port);
  fcntl(fd, F_SETFL, O_NONBLOCK);
  if (connect(fd, (const sockaddr*)&to, sizeof to) == 0) return true;
  int error = errno;
  socklen_t size = sizeof error;
  return error == EINPROGRESS && Wait(fd, POLLOUT, milliseconds) && getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && error == 0;
}
}  // namespace

Loopback CheckLoopback(const char* address, bool vpn) {
  sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(1)};
  if (inet_pton(AF_INET, address, &to.sin_addr) != 1 || (vpn && !LeavesByVPN(to))) return Loopback::kOff;
  // Any VPN may accept the connection itself, so see whether it arrives here.
  Socket listener(SOCK_STREAM), caller(SOCK_STREAM);
  sockaddr_in any = {.sin_len = sizeof any, .sin_family = AF_INET};
  if (bind(listener.fd, (const sockaddr*)&any, sizeof any) != 0 || listen(listener.fd, 4) != 0) return Loopback::kNoAnswer;
  fcntl(listener.fd, F_SETFL, O_NONBLOCK);
  if (!Connect(caller.fd, to, ntohs(LocalAddress(listener.fd).sin_port), 400)) {
    // Some loopbacks carry only the services of iOS. This one is always there.
    Socket lockdown(SOCK_STREAM);
    return Connect(lockdown.fd, to, 62078, 400) ? Loopback::kConnected : Loopback::kNoAnswer;
  }
  const uint16_t port = LocalAddress(caller.fd).sin_port;
  while (Wait(listener.fd, POLLIN, 400)) {
    sockaddr_in from = {};
    socklen_t size = sizeof from;
    const int fd = accept(listener.fd, (sockaddr*)&from, &size);
    if (fd < 0) break;
    close(fd);
    if (from.sin_port == port) return Loopback::kConnected;
  }
  return Loopback::kOtherVPN;
}

// MARK: Port of the debug service

namespace {
struct Search {
  dispatch_queue_t queue = dispatch_queue_create("jit.ports", DISPATCH_QUEUE_SERIAL);
  dispatch_semaphore_t found = dispatch_semaphore_create(0);
  const char* type;
  std::vector<uint16_t> ports;
  std::list<DNSServiceRef> open;
};

void Resolved(DNSServiceRef, DNSServiceFlags, uint32_t, DNSServiceErrorType error, const char*, const char*, uint16_t port,
              uint16_t, const unsigned char*, void* context) {
  Search* search = (Search*)context;
  if (error || std::ranges::count(search->ports, ntohs(port))) return;
  search->ports.push_back(ntohs(port));
  dispatch_semaphore_signal(search->found);
}

void Browsed(DNSServiceRef, DNSServiceFlags flags, uint32_t, DNSServiceErrorType error, const char* name, const char*,
             const char*, void* context) {
  Search* search = (Search*)context;
  if (error || !(flags & kDNSServiceFlagsAdd)) return;
  DNSServiceRef ref = nullptr;
  // Again only this device's own services: an iPhone nearby has the same service.
  if (DNSServiceResolve(&ref, 0, kDNSServiceInterfaceIndexLocalOnly, name, search->type, "local.", Resolved, search)) return;
  search->open.push_back(ref);
  DNSServiceSetDispatchQueue(ref, search->queue);
}
}  // namespace

std::vector<uint16_t> LocalPorts(const char* type) {
  Search search;
  search.type = type;
  Search* const s = &search;
  dispatch_sync(s->queue, ^{
    DNSServiceRef ref = nullptr;
    if (DNSServiceBrowse(&ref, 0, kDNSServiceInterfaceIndexLocalOnly, s->type, "local.", Browsed, s)) return;
    s->open.push_back(ref);
    DNSServiceSetDispatchQueue(ref, s->queue);
  });
  // A moment longer after the first one, in case there are more.
  if (dispatch_semaphore_wait(s->found, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0) usleep(200000);
  dispatch_sync(s->queue, ^{
    // Newest first: deallocating on the queue makes sure that no callback comes after it.
    for (auto ref = s->open.rbegin(); ref != s->open.rend(); ++ref) DNSServiceRefDeallocate(*ref);
    s->open.clear();
  });
  return s->ports;
}
}  // namespace jit

// MARK: Helper

// The part of Foundation's NSExtension that starts an app extension of one's own by its identifier,
// as LiveContainer does. Looking it up that way still works after a sideloading tool has renamed the
// app and its helper.
@protocol OwnExtension
+ (id<OwnExtension>)extensionWithIdentifier:(NSString*)identifier error:(NSError**)error;
- (void)beginExtensionRequestWithInputItems:(NSArray*)items completion:(void (^)(NSUUID* request))completion;
- (void)setRequestCompletionBlock:(void (^)(NSUUID* request, NSArray* items))block;
- (void)setRequestCancellationBlock:(void (^)(NSUUID* request, NSError* error))block;
- (void)setRequestInterruptionBlock:(void (^)(NSUUID* request))block;
@end

namespace jit {
namespace {
id<OwnExtension> running;
void (^finished)(NSString* problem);
int request_number;  // the first answer to a request counts

void Finish(int number, NSString* problem) {
  dispatch_async(dispatch_get_main_queue(), ^{
    if (number != request_number) return;
    ++request_number;
    void (^done)(NSString*) = finished;
    running = nil;
    finished = nil;
    if (done) done(problem.length ? problem : nil);
  });
}

void Start(int number, bool enable, NSData* pairing, const std::vector<uint16_t>& ports) {
  dlopen("/System/Library/Frameworks/ExtensionFoundation.framework/ExtensionFoundation", RTLD_NOW);
  Class<OwnExtension> type = (Class<OwnExtension>)NSClassFromString(@"NSExtension");
  NSError* error = nil;
  NSString* identifier = Helper().bundleIdentifier;
  id<OwnExtension> helper = identifier ? [type extensionWithIdentifier:identifier error:&error] : nil;
  if (!helper) {
    NSLog(@"[jit] no helper: %@", error);
    Finish(number, Local(@"The app's JIT helper is missing. Install the app again and keep its app extension.",
                 @"Pembantu JIT aplikasi ini tidak ada. Pasang ulang aplikasinya dan jangan hapus ekstensinya."));
    return;
  }
  NSMutableArray* list = [NSMutableArray array];
  for (const uint16_t port : ports) [list addObject:@(port)];
  NSExtensionItem* item = [NSExtensionItem new];
  item.userInfo = @{@"request" : [NSPropertyListSerialization dataWithPropertyList:@{
    @"action" : enable ? @"enable" : @"check", @"process" : @(getpid()), @"pairing" : pairing, @"ports" : list,
  } format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil]};
  NSString* stopped = Local(@"The JIT helper stopped. Try again.", @"Pembantu JIT berhenti. Coba lagi.");
  [helper setRequestCompletionBlock:^(NSUUID*, NSArray* items) {
    NSString* problem = ((NSExtensionItem*)items.firstObject).userInfo[@"problem"];
    Finish(number, [problem isKindOfClass:NSString.class] ? problem : stopped);
  }];
  [helper setRequestCancellationBlock:^(NSUUID*, NSError* why) { Finish(number, why.localizedDescription ?: stopped); }];
  [helper setRequestInterruptionBlock:^(NSUUID*) { Finish(number, stopped); }];
  running = helper;
  [helper beginExtensionRequestWithInputItems:@[ item ] completion:^(NSUUID* request) {
    if (!request) Finish(number, Local(@"iOS did not start the JIT helper. Try again.", @"iOS tidak menjalankan pembantu JIT. Coba lagi."));
  }];
}
}  // namespace

void AskHelper(bool enable, void (^done)(NSString* problem)) {
  const bool busy = finished != nil;
  finished = done;
  if (busy) return;
  const int number = request_number;
  NSData* pairing = Pairing();
  if (!pairing) {
    Finish(number, Local(@"Pair with this device first.", @"Pasangkan dulu dengan perangkat ini."));
    return;
  }
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    std::vector<uint16_t> ports = LocalPorts("_remotepairing._tcp");
    NSLog(@"[jit] %zu local debug service ports", ports.size());
    if (!std::ranges::count(ports, 49152)) ports.push_back(49152);  // the usual one
    dispatch_async(dispatch_get_main_queue(), ^{ Start(number, enable, pairing, ports); });
  });
}
}  // namespace jit
