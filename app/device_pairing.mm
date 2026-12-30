#import "device_pairing.h"

#import <BackgroundTasks/BackgroundTasks.h>
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#include <dns_sd.h>

#import "../pairing/pairing.h"
#import "jit.h"
#import "local.h"

NSNotificationName const kPairingChanged = @"kPairingChanged";

namespace {
// The app has to stay awake while the user is in Settings.
const NSTimeInterval kLimit = 5 * 60;

// One run of the pairing library. Its thread owns the port and closes it at the end.
struct Session {
  Pairing* pairing;
  NSData* __strong file;
};
}  // namespace

@implementation DevicePairing {
  Session* _session;
  DNSServiceRef _service;
  NSTimer* _limit;
  UIBackgroundTaskIdentifier _grace;
  id _task;  // BGContinuedProcessingTask, iOS 26
  BOOL _registered;
  BOOL _interrupted;
}

+ (DevicePairing*)shared {
  static DevicePairing* shared = [DevicePairing new];
  return shared;
}

+ (NSString*)name { return @"The Last of Us"; }

- (instancetype)init {
  if ((self = [super init])) {
    _grace = UIBackgroundTaskInvalid;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(returned)
                                               name:UIApplicationDidBecomeActiveNotification object:nil];
  }
  return self;
}

- (BOOL)active { return _phase == PairingPhase::kWaiting || _phase == PairingPhase::kCode; }

- (void)enter:(PairingPhase)phase message:(NSString*)message {
  _phase = phase;
  _message = message;
  if (phase != PairingPhase::kCode) _code = nil;
  NSLog(@"[pairing] phase %d", int(phase));
  [NSNotificationCenter.defaultCenter postNotificationName:kPairingChanged object:self];
}

// The iPhone replaces its earlier pairing with this installation by the same identity.
- (NSString*)identity {
  NSUserDefaults* prefs = NSUserDefaults.standardUserDefaults;
  NSString* identity = [prefs stringForKey:@"Port.PairingIdentity"];
  if (!identity) {
    identity = NSUUID.UUID.UUIDString;
    [prefs setObject:identity forKey:@"Port.PairingIdentity"];
  }
  return identity;
}

- (void)start {
  if (self.active) return;
  _hurry = NO;
  [UNUserNotificationCenter.currentNotificationCenter
      requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
                    completionHandler:^(BOOL, NSError*) {}];
  if (![self open]) return;
  [self enter:PairingPhase::kWaiting message:nil];
  [self stayAwake];
  _limit = [NSTimer scheduledTimerWithTimeInterval:kLimit repeats:NO block:^(NSTimer*) {
    [self endWith:PairingPhase::kFailed message:Local(@"Nothing was paired within five minutes. Try again when you are ready to go to Settings.",
                                                      @"Belum ada pairing dalam lima menit. Coba lagi saat Anda siap membuka Settings.")];
  }];
}

- (void)cancel {
  if (self.active) [self endWith:PairingPhase::kIdle message:nil];
}

- (void)endWith:(PairingPhase)phase message:(NSString*)message {
  [self close];
  [_limit invalidate];
  _limit = nil;
  [self enter:phase message:message];
  [self letSleep:phase == PairingPhase::kDone];
}

// MARK: Port and announcement

- (BOOL)open {
  _interrupted = NO;
  Pairing* pairing = pairing_open(DevicePairing.name.UTF8String, self.identity.UTF8String);
  if (!pairing) {
    [self endWith:PairingPhase::kFailed message:Local(@"iOS did not open a port for pairing. Try again.", @"iOS tidak membuka port untuk pairing. Coba lagi.")];
    return NO;
  }
  Session* session = new Session{pairing, nil};
  _session = session;
  [NSThread detachNewThreadWithBlock:^{
    const PairingEvents events = {
      .context = session,
      .code = [](void* context, const char* code) {
        NSString* text = code ? @(code) : nil;
        Session* from = (Session*)context;
        dispatch_async(dispatch_get_main_queue(), ^{ [DevicePairing.shared session:from code:text]; });
      },
      .paired = [](void* context, const uint8_t* file, size_t size, const char*) {
        ((Session*)context)->file = [NSData dataWithBytes:file length:size];
      },
    };
    const int result = pairing_wait(session->pairing, events);
    // Last, so that no earlier message finds the session gone.
    dispatch_async(dispatch_get_main_queue(), ^{
      [DevicePairing.shared session:session ended:result];
      pairing_close(session->pairing);
      delete session;
    });
  }];

  char service[128] = "";
  uint8_t txt[1024];
  const size_t size = pairing_txt(pairing, txt, sizeof txt);
  pairing_service_name(pairing, service, sizeof service);
  const DNSServiceErrorType error = DNSServiceRegister(&_service, 0, 0, service, "_remotepairing-pairable-host._tcp", nullptr,
      nullptr, htons(pairing_port(pairing)), uint16_t(size), txt,
      [](DNSServiceRef, DNSServiceFlags, DNSServiceErrorType error, const char*, const char*, const char*, void*) {
        if (error) [DevicePairing.shared announcementFailed:error];
      }, nullptr);
  if (error) {
    _service = nullptr;
    [self announcementFailed:error];
    return NO;
  }
  DNSServiceSetDispatchQueue(_service, dispatch_get_main_queue());
  return YES;
}

- (void)close {
  if (_service) DNSServiceRefDeallocate(_service);
  _service = nullptr;
  if (_session) pairing_stop(_session->pairing);
  _session = nullptr;
}

- (void)announcementFailed:(DNSServiceErrorType)error {
  NSLog(@"[pairing] Bonjour error %d", error);
  [self endWith:PairingPhase::kFailed message:error == kDNSServiceErr_PolicyDenied
      ? Local(@"Allow Local Network for this app in Settings › Apps, then try again.", @"Izinkan Local Network untuk aplikasi ini di Settings › Apps, lalu coba lagi.")
      : Local(@"The app could not be announced on the local network. Turn on Wi-Fi, then try again.", @"Aplikasi tidak bisa diumumkan di jaringan lokal. Nyalakan Wi-Fi, lalu coba lagi.")];
}

// MARK: Events

- (void)session:(Session*)session code:(NSString*)code {
  if (session != _session) return;
  if (!code) {
    [self enter:PairingPhase::kWaiting message:Local(@"That attempt did not finish. Tap Pair in Settings again for a new code.",
                                                    @"Percobaan tadi tidak selesai. Ketuk Pair lagi di Settings untuk kode baru.")];
    return;
  }
  _code = code;
  [self enter:PairingPhase::kCode message:nil];
  NSString* title = [NSString stringWithFormat:Local(@"Pairing code %@", @"Kode pairing %@"), code];
  NSString* body = Local(@"Type it in Settings to pair.", @"Ketik di Settings untuk memasangkan.");
  if (@available(iOS 26.0, *)) [(BGContinuedProcessingTask*)_task updateTitle:title subtitle:body];
  [self notify:title body:body];
}

- (void)session:(Session*)session ended:(int)result {
  if (session != _session) return;  // cancelled or replaced
  if (result != kPairingDone) {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
      [self endWith:PairingPhase::kFailed message:Local(@"iOS closed the port for pairing. Try again.", @"iOS menutup port untuk pairing. Coba lagi.")];
    } else {
      // iOS took the port away in the background: a new one as soon as the user is back.
      [self close];
      [self enter:PairingPhase::kWaiting message:nil];
      _interrupted = YES;
    }
    return;
  }
  if (!jit::SavePairing(session->file)) {
    [self endWith:PairingPhase::kFailed message:Local(@"Paired, but iOS did not store the pairing. Try again.", @"Pairing berhasil, tetapi iOS tidak menyimpannya. Coba lagi.")];
    return;
  }
  [self notify:Local(@"Paired", @"Pairing berhasil") body:Local(@"Return to the launcher.", @"Kembali ke launcher.")];
  [self endWith:PairingPhase::kDone message:nil];
}

- (void)notify:(NSString*)title body:(NSString*)body {
  if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) return;
  UNMutableNotificationContent* content = [UNMutableNotificationContent new];
  content.title = title;
  content.body = body;
  content.sound = UNNotificationSound.defaultSound;
  // One at a time: an old code must not stay next to the new one.
  [UNUserNotificationCenter.currentNotificationCenter
      addNotificationRequest:[UNNotificationRequest requestWithIdentifier:@"pairing" content:content trigger:nil]
       withCompletionHandler:nil];
}

// MARK: Background

- (void)stayAwake {
  [self endGrace];
  _hurry = _task == nil;
  _grace = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"pairing" expirationHandler:^{
    // Without the longer task iOS pauses the app now, and may close its port meanwhile.
    if (!self->_task) self->_interrupted = YES;
    [self endGrace];
  }];
  if (@available(iOS 26.0, *)) {
    // iOS may refuse it after a sideloading tool has changed the app's identifier.
    NSString* listed = [[NSBundle.mainBundle objectForInfoDictionaryKey:@"BGTaskSchedulerPermittedIdentifiers"] firstObject];
    NSString* name = [listed stringByReplacingOccurrencesOfString:@"*" withString:@"session"];
    BGTaskScheduler* scheduler = BGTaskScheduler.sharedScheduler;
    if (!name || _task) return;
    if (!_registered) {
      _registered = [scheduler registerForTaskWithIdentifier:name usingQueue:dispatch_get_main_queue() launchHandler:^(BGTask* task) {
        [DevicePairing.shared run:(BGContinuedProcessingTask*)task];
      }];
    }
    if (!_registered) return;
    BGContinuedProcessingTaskRequest* request = [[BGContinuedProcessingTaskRequest alloc] initWithIdentifier:name
        title:Local(@"Pairing with this device", @"Memasangkan dengan perangkat ini") subtitle:@"Settings › Privacy & Security › Developer Mode"];
    request.strategy = BGContinuedProcessingTaskRequestSubmissionStrategyFail;
    NSError* error = nil;
    if (![scheduler submitTaskRequest:request error:&error]) NSLog(@"[pairing] no long background task: %@", error);
  }
}

- (void)run:(BGContinuedProcessingTask*)task API_AVAILABLE(ios(26.0)) {
  if (!self.active) {
    [task setTaskCompletedWithSuccess:NO];
    return;
  }
  _task = task;
  _hurry = NO;
  task.progress.totalUnitCount = 1;
  task.expirationHandler = ^{
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_task = nil;
      // The user stopped it in the banner, or iOS did.
      if (self.active) [self endWith:PairingPhase::kFailed message:Local(@"iOS stopped the pairing. Try again.", @"iOS menghentikan pairing. Coba lagi.")];
    });
  };
  [NSNotificationCenter.defaultCenter postNotificationName:kPairingChanged object:self];
}

- (void)letSleep:(BOOL)success {
  if (@available(iOS 26.0, *)) {
    BGContinuedProcessingTask* task = _task;
    task.progress.completedUnitCount = 1;
    [task setTaskCompletedWithSuccess:success];
  }
  _task = nil;
  [self endGrace];
}

- (void)endGrace {
  if (_grace == UIBackgroundTaskInvalid) return;
  [UIApplication.sharedApplication endBackgroundTask:_grace];
  _grace = UIBackgroundTaskInvalid;
}

// Back from a pause: go on with a new port.
- (void)returned {
  if (!self.active || !_interrupted) return;
  _interrupted = NO;
  if (_phase == PairingPhase::kCode) {  // the iPhone may still be waiting for it
    [self stayAwake];
    return;
  }
  [self close];
  if (![self open]) return;
  [self enter:PairingPhase::kWaiting message:Local(@"iOS paused the app before the pairing was done. Go to Settings again.",
                                                  @"iOS menjeda aplikasi sebelum pairing selesai. Buka Settings lagi.")];
  [self stayAwake];
}
@end
