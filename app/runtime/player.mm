// SPDX-License-Identifier: GPL-2.0-or-later
#import "player.h"

// A build made with build-game.sh holds one compiled title (TLOU_GAME_ID). The usual build holds
// none: it translates the chosen folder's game on this device, once, and runs the result.
#if defined(TLOU_PS4RECOMP)
#import "ios_screen.h"
#import "ps4_vfs.h"
#import "recomp_runtime.h"
#import "../fps_counter.h"
#import "../port_settings.h"
#import "../touch_controls.h"
#import "../game_folder.h"
#include <fcntl.h>
#include <os/proc.h>
#include <sys/stat.h>
#include <unistd.h>

#if defined(TLOU_GAME_ID)
extern "C" int tlou_run_guest(const char* image);
#else
#import "recomp_program.h"
extern "C" char* recomp_translate(const char* elf, const char* app, const char* out, int workers, long long memory_limit,
                                  void (*progress)(double share, void* context), void* context);
#endif

extern "C" uint64_t ps4_metal_screen_presented_count(void);

static NSString* Local(NSString* english, NSString* indonesian) {
  return [NSLocale.preferredLanguages.firstObject hasPrefix:@"id"] ? indonesian : english;
}

// Keep the first part of the most recent startup log in this app's own cache.
// Restore both streams after startup, or sooner if the game logs heavily.
static void CaptureStartup(void) {
  NSURL* dir = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
  if (!dir) return;
  NSURL* log = [dir URLByAppendingPathComponent:@"TLOU-startup.log"];
  int fd = open(log.fileSystemRepresentation, O_CREAT | O_TRUNC | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0) return;
  int out = dup(STDOUT_FILENO), err = dup(STDERR_FILENO);
  if (out < 0 || err < 0) {
    if (out >= 0) close(out);
    if (err >= 0) close(err);
    close(fd);
    return;
  }
  fflush(stdout);
  fflush(stderr);
  dup2(fd, STDOUT_FILENO);
  dup2(fd, STDERR_FILENO);
  fprintf(stderr, "[TLOU] Starting on the PS4Recomp iOS runtime.\n");
  dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
      dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
  dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, 100000000);
  __block int seconds = 0;
  dispatch_source_set_event_handler(timer, ^{
    fflush(stdout);
    struct stat st = {};
    if (++seconds < 600 && fstat(fd, &st) == 0 && st.st_size < 8 * 1024 * 1024) return;
    dup2(out, STDOUT_FILENO);
    dup2(err, STDERR_FILENO);
    close(out);
    close(err);
    close(fd);
    dispatch_source_cancel(timer);
  });
  dispatch_resume(timer);
}

@interface GameScreen : UIViewController
@property(nonatomic) NSURL* folder;
@property(nonatomic) NSURL* image;
@property(nonatomic) TouchControls* controls;
@property(nonatomic) BOOL started;
@property(nonatomic) UILabel* status;          // what happens before the game draws
@property(nonatomic) UIProgressView* progress;
@property(nonatomic) FPSCounter* fps;
@end

#if !defined(TLOU_GAME_ID)
// Where the translation of this game is kept. The name changes with the app and with the game's
// program, so an old translation is never used.
static NSURL* TranslationFolder(NSURL* game) {
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* support = [files URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:nil];
  NSURL* all = [support URLByAppendingPathComponent:@"Translated" isDirectory:YES];
  if (!support || ![files createDirectoryAtURL:all withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
  [all setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
  NSString* build = [NSString stringWithFormat:@"b%@-", [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"]];
  for (NSString* name in [files contentsOfDirectoryAtPath:all.path error:nil]) {
    if (![name hasPrefix:build]) [files removeItemAtURL:[all URLByAppendingPathComponent:name] error:nil];
  }
  NSMutableString* name = [build mutableCopy];
  for (NSString* part in @[ @"eboot.bin", @"sce_module/libc.prx", @"sce_module/libSceFios2.prx" ]) {
    NSDictionary* info = [files attributesOfItemAtPath:[game URLByAppendingPathComponent:part].path error:nil];
    [name appendFormat:@"%llx-%llx.", info.fileSize, (unsigned long long)info.fileModificationDate.timeIntervalSince1970];
  }
  return [all URLByAppendingPathComponent:name isDirectory:YES];
}

static void ReportProgress(double share, void* context) {
  static double shown;
  if (share < shown) shown = 0;  // another run
  if (share - shown < 0.005 && share < 1) return;
  shown = share;
  UIProgressView* bar = (__bridge UIProgressView*)context;
  dispatch_async(dispatch_get_main_queue(), ^{ bar.progress = (float)share; });
}
#endif

@implementation GameScreen
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  self.controls = [[TouchControls alloc] initWithFrame:self.view.bounds];
  self.controls.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:self.controls];
  self.status = [UILabel new];
  self.status.textColor = UIColor.whiteColor;
  self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  self.status.textAlignment = NSTextAlignmentCenter;
  self.status.numberOfLines = 0;
  self.status.accessibilityIdentifier = @"game.status";
  self.progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
  self.progress.hidden = YES;
  UIStackView* column = [[UIStackView alloc] initWithArrangedSubviews:@[ self.status, self.progress ]];
  column.axis = UILayoutConstraintAxisVertical;
  column.spacing = 18;
  column.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:column];
  [NSLayoutConstraint activateConstraints:@[
    [column.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    [column.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    [column.widthAnchor constraintLessThanOrEqualToConstant:520],
    [column.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-40],
    [self.progress.widthAnchor constraintGreaterThanOrEqualToConstant:260],
  ]];
  self.controls.hidden = YES;
  if (port_settings::ShowFPS()) {
    self.fps = [[FPSCounter alloc] initWithTarget:port_settings::FrameRate() frames:^{ return ps4_metal_screen_presented_count(); }];
    [self.fps showIn:self.view];
  }
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pauseControls:)
     name:UIApplicationWillResignActiveNotification object:nil];
}

- (void)pauseControls:(NSNotification*)note { [self.controls releaseAll]; }

// Text before the game starts; nil hides it and shows the game with its controls.
- (void)show:(NSString*)text progress:(BOOL)progress {
  dispatch_async(dispatch_get_main_queue(), ^{
    self.status.text = text;
    self.progress.hidden = !progress;
    self.controls.hidden = text != nil;
  });
}

// Runs the game on this thread and returns why it ended.
- (NSString*)run {
#if defined(TLOU_GAME_ID)
  [self show:nil progress:NO];
  ps4_vfs_init(self.folder.fileSystemRepresentation, true);
  ps4_host_settings_init();
  return tlou_run_guest(self.image.fileSystemRepresentation) == 0 ? Local(@"Game session ended.", @"Sesi game berakhir.")
      : Local(@"Could not initialize the guest image or memory.", @"Memori game tidak bisa disiapkan.");
#else
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* translation = TranslationFolder(self.folder);
  if (!translation) return Local(@"This app's storage is not available.", @"Penyimpanan aplikasi ini tidak tersedia.");
  if (![files fileExistsAtPath:translation.path]) {
    [self show:Local(@"Preparing the game for this device.\nThis happens only the first time. Keep the app open.",
                     @"Menyiapkan game untuk perangkat ini.\nHanya terjadi sekali. Biarkan aplikasi tetap terbuka.") progress:YES];
    NSURL* partial = [translation URLByAppendingPathExtension:@"part"];
    [files removeItemAtURL:partial error:nil];
    NSError* error = nil;
    if (![files createDirectoryAtURL:partial withIntermediateDirectories:YES attributes:nil error:&error]) return error.localizedDescription;
    const size_t available = os_proc_available_memory();
    char* problem = recomp_translate([self.folder URLByAppendingPathComponent:@"eboot.bin"].fileSystemRepresentation,
        self.folder.fileSystemRepresentation, partial.fileSystemRepresentation, 4,
        available ? (long long)(available / 2) : 3LL << 30, ReportProgress, (__bridge void*)self.progress);
    if (problem) {
      NSString* text = [NSString stringWithFormat:Local(@"The game could not be prepared: %s", @"Game tidak bisa disiapkan: %s"), problem];
      free(problem);
      [files removeItemAtURL:partial error:nil];
      return text;
    }
    if (![files moveItemAtURL:partial toURL:translation error:&error]) return error.localizedDescription;
  }
  while (!recomp_can_run_programs()) {
    [self show:Local(@"The game is ready. Now enable JIT for this app, for example with StikDebug.\nThe game starts by itself once JIT is on.",
                     @"Game sudah siap. Sekarang aktifkan JIT untuk aplikasi ini, misalnya dengan StikDebug.\nGame mulai sendiri begitu JIT aktif.") progress:NO];
    [NSThread sleepForTimeInterval:0.5];
  }
  [self show:nil progress:NO];
  ps4_vfs_init(self.folder.fileSystemRepresentation, true);
  ps4_host_settings_init();
  char error[256] = "";
  if (recomp_run_program(translation.fileSystemRepresentation, recomp_host_symbols, recomp_host_symbol_count, error, sizeof(error)))
    return Local(@"Game session ended.", @"Sesi game berakhir.");
  // Prepared again next time: the files may be the reason.
  [files removeItemAtURL:translation error:nil];
  return [NSString stringWithFormat:Local(@"The game could not start: %s", @"Game tidak bisa dimulai: %s"), error];
#endif
}

- (void)finish:(NSString*)reason {
  ios_screen_set_host(nil);
  UIApplication.sharedApplication.idleTimerDisabled = NO;
  [self.controls releaseAll];
  [self.controls removeFromSuperview];
  [self.fps stop];
  [self.fps removeFromSuperview];
  UILabel* label = [[UILabel alloc] initWithFrame:self.view.bounds];
  label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  label.backgroundColor = UIColor.blackColor;
  label.textAlignment = NSTextAlignmentCenter;
  label.textColor = UIColor.whiteColor;
  label.numberOfLines = 0;
  // The runtime owns process-global thread and module tables. Do not start it twice.
  label.text = [reason stringByAppendingString:Local(@"\nClose and reopen the launcher to try again.",
                                                     @"\nTutup lalu buka lagi launcher untuk mencoba kembali.")];
  [self.view addSubview:label];
}

- (void)viewDidAppear:(BOOL)animated {
  [super viewDidAppear:animated];
  if (self.started) return;
  self.started = YES;
  CaptureStartup();
  UIApplication.sharedApplication.idleTimerDisabled = YES;
  ios_screen_set_host(self.view);
  NSThread* thread = [[NSThread alloc] initWithBlock:^{
    @autoreleasepool {
      NSString* message;
      const GameCheck game = CheckGame(self.folder);
      if (game.state != GameState::kReady || ![game.url isEqual:self.folder]) {
        message = Local(@"The selected game folder is no longer available.", @"Folder game yang dipilih tidak tersedia lagi.");
      } else {
        message = [self run];
      }
      dispatch_async(dispatch_get_main_queue(), ^{ [self finish:message]; });
    }
  }];
  thread.name = @"PS4Recomp";
  thread.stackSize = 64 * 1024 * 1024;
  thread.qualityOfService = NSQualityOfServiceUserInitiated;
  [thread start];
}
@end
#endif

GameRunner MakeRuntimePlayer(UIWindow* window) {
#if defined(TLOU_PS4RECOMP)
  NSURL* image = nil;
#if defined(TLOU_GAME_ID)
  image = [NSBundle.mainBundle URLForResource:@"guest_image" withExtension:@"bin"];
  NSNumber* size = nil;
  if (![image getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size.unsignedLongLongValue) return nil;
#endif
  __weak UIWindow* target = window;
  return ^(NSURL* folder) {
    GameScreen* screen = [GameScreen new];
    screen.folder = folder;
    screen.image = image;
    target.rootViewController = screen;
  };
#else
  // The simulator build has no game engine.
  return nil;
#endif
}
