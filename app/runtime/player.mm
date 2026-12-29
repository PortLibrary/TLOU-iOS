// SPDX-License-Identifier: GPL-2.0-or-later
#import "player.h"

#if defined(TLOU_GAME_ID)
#import "ios_screen.h"
#import "ps4_vfs.h"
#import "recomp_runtime.h"
#import "../touch_controls.h"
#import "../game_folder.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

extern "C" int tlou_run_guest(const char* image);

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
  fprintf(stderr, "[TLOU] Starting %s on the PS4Recomp iOS runtime.\n", TLOU_GAME_ID);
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
@end

@implementation GameScreen
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  self.controls = [[TouchControls alloc] initWithFrame:self.view.bounds];
  self.controls.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:self.controls];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pauseControls:)
     name:UIApplicationWillResignActiveNotification object:nil];
}

- (void)pauseControls:(NSNotification*)note { [self.controls releaseAll]; }

- (void)finish:(NSString*)reason {
  ios_screen_set_host(nil);
  UIApplication.sharedApplication.idleTimerDisabled = NO;
  [self.controls releaseAll];
  [self.controls removeFromSuperview];
  UILabel* label = [[UILabel alloc] initWithFrame:self.view.bounds];
  label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  label.backgroundColor = UIColor.blackColor;
  label.textAlignment = NSTextAlignmentCenter;
  label.textColor = UIColor.whiteColor;
  label.numberOfLines = 0;
  // The runtime owns process-global thread and module tables. Do not start it twice.
  label.text = [reason stringByAppendingString:@"\nClose and reopen the launcher to try again."];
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
        message = @"The selected game folder is no longer available.";
      } else {
        ps4_vfs_init(self.folder.fileSystemRepresentation, true);
        ps4_host_settings_init();
        int status = tlou_run_guest(self.image.fileSystemRepresentation);
        message = status == 0 ? @"Game session ended." : @"Could not initialize the guest image or memory.";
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
#if defined(TLOU_GAME_ID)
  NSURL* image = [NSBundle.mainBundle URLForResource:@"guest_image" withExtension:@"bin"];
  NSNumber* size = nil;
  if (![image getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size.unsignedLongLongValue) return nil;
  __weak UIWindow* target = window;
  return ^(NSURL* folder) {
    GameScreen* screen = [GameScreen new];
    screen.folder = folder;
    screen.image = image;
    target.rootViewController = screen;
  };
#else
  // A runtime library alone contains no title-specific dispatch table or game image.
  return nil;
#endif
}
