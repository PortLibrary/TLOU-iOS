#import <XCTest/XCTest.h>
#import "../app/launcher.h"
#import "../app/game_folder.h"
#import "../app/fps_counter.h"
#import "../app/port_settings.h"
#import "../app/jit_screen.h"
#import "../app/touch_controls.h"
#import "../app/touch_input.h"
#include <dns_sd.h>
#include <netinet/in.h>
#include <stdlib.h>

@interface UIViewController (LauncherReview)
- (void)displayGame:(const GameCheck&)check;
- (void)endIntro;
- (void)openFolderDetails;
@end

static NSString* Env(const char* name) { const char* v = getenv(name); return v ? @(v) : nil; }

static UIView* Element(UIView* root, NSString* name) {
  if ([root.accessibilityIdentifier isEqual:name]) return root;
  for (UIView* child in root.subviews) {
    UIView* found = Element(child, name);
    if (found) return found;
  }
  return nil;
}

static void Shot(UIView* view, NSString* name) {
  UIImage* image = [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext* ctx) {
    [view.layer renderInContext:ctx.CGContext];
  }];
  if (NSString* out = Env("FPS_SHOTS")) [UIImagePNGRepresentation(image) writeToFile:[out stringByAppendingFormat:@"/%@.png", name] atomically:YES];
}

@interface FolderFlowTests : XCTestCase
@end

@implementation FolderFlowTests
- (void)testFolderStateTransitions {
  NSFileManager* fm = NSFileManager.defaultManager;
  NSURL* docs = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  XCTAssertTrue([fm createDirectoryAtURL:docs withIntermediateDirectories:YES attributes:nil error:nil]);
  __block BOOL started = NO;
  UIViewController* home = MakeLauncher(docs, ^(NSURL* folder) { started = YES; });
  UIView* view = home.view;
  view.frame = CGRectMake(0, 0, 852, 393);
  [view layoutIfNeeded];
  [home endIntro];
  UIButton* button = (UIButton*)Element(view, @"game.play");
  UIButton* select = (UIButton*)Element(view, @"game.folder");
  UILabel* detail = (UILabel*)Element(view, @"game.detail");
  XCTestExpectation* initial = [self expectationForPredicate:
      [NSPredicate predicateWithFormat:@"text CONTAINS 'CUSA00552'"] evaluatedWithObject:detail handler:nil];
  [self waitForExpectations:@[initial] timeout:5];
  XCTAssertFalse(button.hidden);
  XCTAssertFalse(button.enabled);
  XCTAssertTrue(select.enabled);
  XCTAssertTrue([detail.text containsString:@"any folder"]);
  XCTAssertEqualObjects(((UILabel*)Element(view, @"game.heading")).text, @"Load your extracted game and select the game folder");
  XCTAssertTrue([select.accessibilityLabel hasPrefix:@"Select Folder"]);
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.count, 3u);
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.firstObject, select);
  XCTAssertFalse(started);
  [view layoutIfNeeded];
  for (UIButton* b in @[ button, select ]) {
    XCTAssertGreaterThanOrEqual(b.bounds.size.height, 44);
    XCTAssertTrue(CGRectContainsRect(view.bounds, [b convertRect:b.bounds toView:view]));
  }
  UIImage* picture = [[[UIGraphicsImageRenderer alloc] initWithBounds:view.bounds] imageWithActions:^(UIGraphicsImageRendererContext* ctx) {
    [view.layer renderInContext:ctx.CGContext];
  }];
  if (NSString* out = Env("FPS_SHOTS")) [UIImagePNGRepresentation(picture) writeToFile:[out stringByAppendingString:@"/home.png"] atomically:YES];
  XCTAttachment* empty = [XCTAttachment attachmentWithImage:picture];
  empty.name = @"Select Folder";
  empty.lifetime = XCTAttachmentLifetimeKeepAlways;
  [self addAttachment:empty];
  NSURL* folder = [docs URLByAppendingPathComponent:@"MyGame" isDirectory:YES];
  [fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
  [[NSMutableData dataWithLength:8] writeToURL:[folder URLByAppendingPathComponent:@"eboot.bin"] atomically:YES];
  GameCheck incomplete = FindGame(docs);
  XCTAssertTrue(incomplete.state == GameState::kProblem);
  [home displayGame:incomplete];
  XCTAssertFalse(button.enabled);
  XCTAssertTrue([detail.text containsString:@"param.sfo"]);
  // Exercise presentation of a positive check result without executing a game.
  GameCheck ready{GameState::kReady, folder, @"CUSA00552  ·  v1.00"};
  [home displayGame:ready];
  [view layoutIfNeeded];
  XCTAssertTrue(button.enabled);
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.firstObject, button);
  XCTAssertTrue([detail.text containsString:@"PLAY"]);
  XCTAssertTrue([((UILabel*)Element(view, @"game.heading")).text containsString:@"MyGame"]);
  XCTAssertFalse(started);
  [home displayGame:incomplete];
  XCTAssertFalse(button.enabled);
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.firstObject, select);
  XCTAssertTrue([fm removeItemAtURL:docs error:nil]);
}


- (void)testGraphicsPresets {
  NSUserDefaults* prefs = NSUserDefaults.standardUserDefaults;
  for (NSString* key in prefs.dictionaryRepresentation) if ([key hasPrefix:@"Port."]) [prefs removeObjectForKey:key];
  XCTAssertEqual(port_settings::GraphicsPreset(), port_settings::RecommendedPreset());
  port_settings::SetGraphicsPreset(0);
  port_settings::Apply();
  XCTAssertEqual(port_settings::GraphicsPreset(), 0);
  XCTAssertEqualObjects(Env("PS4_FPS_LIMIT"), @"30");
  XCTAssertEqualObjects(Env("PS4_GNM_HALF_TARGETS"), @"1");
  XCTAssertEqualObjects(Env("PS4_UPSCALE"), @"off");
  XCTAssertEqualObjects(Env("PS4_MAX_ANISO"), @"1");
  XCTAssertEqualObjects(Env("PS4_GNM_TEX_DROP_MIPS"), @"1");
  XCTAssertEqualObjects(Env("PS4_GNM_TEX_CACHE_MB"), @"320");
  XCTAssertEqualObjects(Env("PS4_GNM_GPU_BUDGET_MB"), @"2500");
  XCTAssertEqualObjects(Env("PS4_NEO_MODE"), @"0");
  port_settings::SetGraphicsPreset(2);
  port_settings::Apply();
  XCTAssertEqualObjects(Env("PS4_FPS_LIMIT"), @"60");
  XCTAssertEqualObjects(Env("PS4_GNM_HALF_TARGETS"), @"0");
  XCTAssertEqualObjects(Env("PS4_UPSCALE"), @"metalfx");
  XCTAssertNil(Env("PS4_MAX_ANISO"));
  XCTAssertEqualObjects(Env("PS4_GNM_TEX_DROP_MIPS"), @"0");
  XCTAssertNil(Env("PS4_GNM_TEX_CACHE_MB"));
  XCTAssertNil(Env("PS4_GNM_GPU_BUDGET_MB"));
  // The controls follow the preset, and the preset follows the controls.
  UIStackView* stack = [[UIStackView alloc] initWithArrangedSubviews:port_settings::GraphicsRows()];
  UISegmentedControl* preset = (UISegmentedControl*)Element(stack, @"graphics.preset");
  UISegmentedControl* rate = (UISegmentedControl*)((UIStackView*)stack.arrangedSubviews[1]).arrangedSubviews.lastObject;
  XCTAssertEqual(preset.selectedSegmentIndex, 2);
  XCTAssertEqual(rate.selectedSegmentIndex, 1);
  preset.selectedSegmentIndex = 0;
  [preset sendActionsForControlEvents:UIControlEventValueChanged];
  XCTAssertEqual(rate.selectedSegmentIndex, 0);
  rate.selectedSegmentIndex = 1;
  [rate sendActionsForControlEvents:UIControlEventValueChanged];
  XCTAssertEqual(preset.selectedSegmentIndex, -1);
  XCTAssertEqual(port_settings::GraphicsPreset(), -1);
  for (NSString* key in prefs.dictionaryRepresentation) if ([key hasPrefix:@"Port."]) [prefs removeObjectForKey:key];
}

- (void)pause:(NSTimeInterval)seconds {
  [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// The controls fade out without a touch, stay while a finger is on them, and come back with a touch.
- (void)testTouchControlsHideWhenIdle {
  [NSUserDefaults.standardUserDefaults removeObjectForKey:@"HideTouchWhenIdle"];
  UIWindow* window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 874, 402)];
  TouchControls* controls = [[TouchControls alloc] initWithFrame:window.bounds];
  XCTAssertEqual(controls.idleTime, 5);
  controls.idleTime = 0.3;
  window.hidden = NO;
  [window addSubview:controls];
  [controls layoutIfNeeded];
  const CGFloat shown = controls.alpha;
  XCTAssertGreaterThan(shown, 0.2);
  [self pause:0.5];
  XCTAssertFalse(controls.faded);  // the screen to try them never hides them
  controls.hidesWhenIdle = YES;
  UIView *cross = nil, *move = nil;
  for (UIView* piece in controls.subviews) {
    if ([piece.accessibilityLabel isEqual:@"Cross"]) cross = piece;
    if ([piece.accessibilityLabel isEqual:@"Move stick"]) move = piece;
  }
  XCTAssertEqual([controls hitTest:cross.center withEvent:nil], cross);
  XCTAssertNil([controls hitTest:CGPointMake(437, 120) withEvent:nil]);
  [self pause:0.5];
  XCTAssertTrue(controls.faded);
  XCTAssertEqual(controls.alpha, 0);
  // A touch on a button nobody sees only brings the controls back.
  XCTAssertEqual([window hitTest:cross.center withEvent:nil], controls);
  XCTAssertEqual([window hitTest:CGPointMake(437, 120) withEvent:nil], controls);
  PortTouchState pad;
  NSSet<UITouch*>* finger = [NSSet setWithObject:[UITouch new]];
  [controls touchesBegan:finger withEvent:nil];
  XCTAssertFalse(controls.faded);
  XCTAssertEqualWithAccuracy(controls.alpha, shown, 0.01);
  PortTouchRead(1, &pad);
  XCTAssertEqual(pad.buttons, 0u);
  XCTAssertEqual([window hitTest:cross.center withEvent:nil], cross);
  [self pause:0.5];
  XCTAssertTrue(controls.faded);
  // A stick works at once, and nothing fades while a finger is on it.
  XCTAssertEqual([window hitTest:move.center withEvent:nil], move);
  [move touchesBegan:finger withEvent:nil];
  XCTAssertFalse(controls.faded);
  [self pause:0.6];
  XCTAssertFalse(controls.faded);
  PortTouchRead(2, &pad);
  XCTAssertNotEqual(pad.lx, 128);
  [move touchesEnded:finger withEvent:nil];
  PortTouchRead(3, &pad);
  XCTAssertEqual(pad.lx, 128);
  XCTAssertFalse(controls.faded);
  [self pause:0.5];
  XCTAssertTrue(controls.faded);
  // Turned off in Settings: they come back and stay.
  UIStackView* rows = [[UIStackView alloc] initWithArrangedSubviews:port_settings::ControllerRows()];
  UISwitch* hide = (UISwitch*)Element(rows, @"touch.hide");
  XCTAssertTrue(hide.on);
  hide.on = NO;
  [hide sendActionsForControlEvents:UIControlEventValueChanged];
  [self pause:0.5];
  XCTAssertFalse(controls.faded);
  XCTAssertEqualWithAccuracy(controls.alpha, shown, 0.01);
  [NSUserDefaults.standardUserDefaults removeObjectForKey:@"HideTouchWhenIdle"];
  // Behind the messages before the game starts nothing counts; it starts when they are shown.
  controls.hidden = YES;
  [self pause:0.5];
  XCTAssertFalse(controls.faded);
  controls.hidden = NO;
  [self pause:0.5];
  XCTAssertTrue(controls.faded);
  [controls removeFromSuperview];
  window.hidden = YES;
}

// Small, out of the way of touches, and green, amber or red for the frame rate the game should reach.
- (void)testFPSCounter {
  NSUserDefaults* prefs = NSUserDefaults.standardUserDefaults;
  [prefs setObject:@"1" forKey:@"Port.MTL_HUD_ENABLED"];  // the switch of earlier versions
  port_settings::Apply();
  XCTAssertTrue(port_settings::ShowFPS());
  XCTAssertEqualObjects(Env("MTL_HUD_ENABLED"), @"0");
  [prefs setObject:@"0" forKey:@"Port.TLOU_FPS"];
  port_settings::Apply();
  XCTAssertFalse(port_settings::ShowFPS());
  [prefs removeObjectForKey:@"Port.TLOU_FPS"];
  [prefs removeObjectForKey:@"Port.MTL_HUD_ENABLED"];

  UIView* screen = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 852, 393)];
  NSMutableArray<UIImage*>* shots = [NSMutableArray array];
  const int rates[] = {60, 41, 9};
  for (int rate : rates) {
    CAGradientLayer* scene = [CAGradientLayer layer];
    scene.frame = screen.bounds;
    scene.colors = @[ (id)[UIColor colorWithRed:0.55 green:0.58 blue:0.5 alpha:1].CGColor, (id)[UIColor colorWithRed:0.12 green:0.14 blue:0.12 alpha:1].CGColor ];
    screen.layer.sublayers = @[ scene ];
    FPSCounter* counter = [[FPSCounter alloc] initWithTarget:60 frames:^{ return uint64_t(0); }];
    [counter showIn:screen];
    [counter stop];
    [counter read:0 at:0];
    XCTAssertTrue(counter.hidden);
    for (int i = 0; i < 6; ++i) [counter read:100 + uint64_t(rate * i / 2) at:10 + i * 0.5];
    [screen layoutIfNeeded];
    XCTAssertFalse(counter.hidden);
    XCTAssertEqual(((UILabel*)Element(counter, @"game.fps.number")).text.intValue, rate);
    XCTAssertLessThanOrEqual(counter.bounds.size.width, 64);
    XCTAssertLessThanOrEqual(counter.bounds.size.height, 20);
    XCTAssertNil([counter hitTest:CGPointMake(5, 5) withEvent:nil]);
    [shots addObject:[[[UIGraphicsImageRenderer alloc] initWithSize:screen.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext* ctx) {
      [screen.layer renderInContext:ctx.CGContext];
    }]];
    [counter removeFromSuperview];
  }
  for (NSUInteger i = 0; i < shots.count; ++i) {
    if (NSString* out = Env("FPS_SHOTS")) [UIImagePNGRepresentation(shots[i]) writeToFile:[out stringByAppendingFormat:@"/fps%d.png", rates[i]] atomically:YES];
  }
}

// Without the engine a good folder is still named as loaded.
- (void)testFolderWithoutEngine {
  UIViewController* home = MakeLauncher(NSFileManager.defaultManager.temporaryDirectory, nil);
  UIView* view = home.view;
  view.frame = CGRectMake(0, 0, 852, 393);
  [home endIntro];
  NSURL* folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"MyGame" isDirectory:YES];
  [home displayGame:(GameCheck{GameState::kReady, folder, @"CUSA00552  ·  v1.00", folder})];
  [view layoutIfNeeded];
  XCTAssertFalse(((UIButton*)Element(view, @"game.play")).enabled);
  XCTAssertTrue([((UILabel*)Element(view, @"game.heading")).text containsString:@"MyGame"]);
  XCTAssertEqualObjects(((UILabel*)Element(view, @"game.detail")).text, @"Load your extracted game and select the game folder");
  Shot(view, @"loaded");
  XCTAssertTrue([((UIButton*)Element(view, @"game.folder")).accessibilityLabel hasPrefix:@"Select Folder"]);
  UIView* details = Element(view, @"game.details");
  XCTAssertFalse(details.hidden);
  XCTAssertTrue(CGRectContainsRect(view.bounds, [details convertRect:details.bounds toView:view]));
}

// MARK: JIT


static NSString* AllText(UIView* root) {
  NSMutableString* text = [NSMutableString string];
  if ([root isKindOfClass:UILabel.class]) [text appendFormat:@"%@\n", ((UILabel*)root).text];
  for (UIView* child in root.subviews) [text appendString:AllText(child)];
  return text;
}

// Every step tells what to do next, and fits on an iPhone in landscape.
- (void)testJITSteps {
  UIWindowScene* scene = (UIWindowScene*)UIApplication.sharedApplication.connectedScenes.anyObject;
  UIWindow* screen = [[UIWindow alloc] initWithWindowScene:scene];
  screen.frame = CGRectMake(0, 0, 760, 393);
  screen.hidden = NO;
  screen.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.11 alpha:1];
  screen.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  screen.tintColor = [UIColor colorWithRed:0.71 green:0.95 blue:0.24 alpha:1];
  JITPanel* panel = [JITPanel new];
  panel.translatesAutoresizingMaskIntoConstraints = NO;
  [screen addSubview:panel];
  [NSLayoutConstraint activateConstraints:@[
    [panel.topAnchor constraintEqualToAnchor:screen.topAnchor constant:16],
    [panel.leadingAnchor constraintEqualToAnchor:screen.leadingAnchor constant:22],
    [panel.trailingAnchor constraintEqualToAnchor:screen.trailingAnchor constant:-22],
  ]];
  using jit::Loopback, jit::Support;
  struct Case { NSString* name; JITState state; NSString* expected; const char* button; BOOL check; };
  JITState fresh{.support = Support::kBuiltIn};
  JITState waiting = fresh; waiting.phase = PairingPhase::kWaiting; waiting.hurry = true; waiting.message = @"That attempt did not finish. Tap Pair in Settings again for a new code.";
  JITState code = fresh; code.phase = PairingPhase::kCode; code.code = @"042917";
  JITState failed = fresh; failed.phase = PairingPhase::kFailed; failed.message = @"Allow Local Network for this app in Settings › Apps, then try again.";
  JITState paired = fresh; paired.paired = true; paired.clash = true;
  JITState other = paired; other.profile = true; other.loopback = Loopback::kOtherVPN;
  JITState ready = other; ready.loopback = Loopback::kConnected; ready.result = @"";
  JITState again = ready; again.phase = PairingPhase::kWaiting;
  JITState old{.support = Support::kOldSystem}, stripped{.support = Support::kNoHelper};
  const Case cases[] = {
    {@"fresh", fresh, @"Get Clash Mi", "jit.pair", NO}, {@"waiting", waiting, @"“Pair with The Last of Us”", "jit.cancel", NO},
    {@"code", code, @"042917", "jit.cancel", NO}, {@"failed", failed, @"Try Again", "jit.pair", NO},
    {@"paired", paired, @"Add Profile", "jit.loopback", NO}, {@"othervpn", other, @"Another VPN is on", "jit.loopback", NO},
    {@"ready", ready, @"✓ Ready", "jit.pair", YES}, {@"again", again, @"✓ Connected", "jit.cancel", NO},
    {@"old", old, @"StikDebug", nullptr, NO}, {@"stripped", stripped, @"extension", nullptr, NO},
  };
  for (const Case& c : cases) {
    [panel show:c.state];
    [screen layoutIfNeeded];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    XCTAssertTrue([AllText(panel) containsString:c.expected], @"%@: %@", c.name, AllText(panel));
    XCTAssertTrue(CGRectContainsRect(screen.bounds, panel.frame), @"%@", c.name);
    if (c.button) {
      UIButton* button = (UIButton*)Element(panel, @(c.button));
      XCTAssertTrue(button.enabled, @"%@", c.name);
      XCTAssertGreaterThanOrEqual(button.bounds.size.height, 44);
      XCTAssertEqual(((UIButton*)Element(panel, @"jit.check")).enabled, c.check, @"%@", c.name);
    }
    Shot(screen, [@"jit-" stringByAppendingString:c.name]);
  }
  XCTAssertEqualObjects(({ [panel show:code]; Element(panel, @"jit.code").accessibilityLabel; }), @"0 4 2 9 1 7");
  screen.hidden = YES;
}

- (void)testLoopbackAndPorts {
  // Its own address leads back here, though not through a VPN. Nothing answers at a documentation address.
  XCTAssertTrue(jit::CheckLoopback("127.0.0.1", false) == jit::Loopback::kConnected);
  XCTAssertTrue(jit::CheckLoopback("127.0.0.1", true) == jit::Loopback::kOff);
  XCTAssertTrue(jit::CheckLoopback("192.0.2.1", false) == jit::Loopback::kNoAnswer);
  XCTAssertTrue(jit::CheckLoopback("nonsense", false) == jit::Loopback::kOff);
  XCTAssertFalse(jit::Attached() && !getenv("DYLD_INSERT_LIBRARIES"));
  XCTAssertTrue(jit::GetSupport() == jit::Support::kSimulator);

  DNSServiceRef services[2] = {};
  const uint16_t ports[] = {50123, 50124};
  for (int i = 0; i < 2; ++i) {
    // Only for this Mac; iOS refuses types that Info.plist does not list.
    XCTAssertEqual(DNSServiceRegister(&services[i], 0, kDNSServiceInterfaceIndexLocalOnly, i ? "tlou-second" : "tlou-first", "_remotepairing._tcp", nullptr, nullptr, htons(ports[i]), 0, nullptr, nullptr, nullptr), 0);
  }
  std::vector<uint16_t> found;
  for (int i = 0; i < 5 && found.size() < 2; ++i) found = jit::LocalPorts("_remotepairing._tcp");
  for (const uint16_t port : ports) XCTAssertEqual(std::count(found.begin(), found.end(), port), 1);
  for (DNSServiceRef s : services) DNSServiceRefDeallocate(s);
}

- (void)testPairingFileIsKept {
  NSData* before = jit::Pairing();
  NSData* one = [@"one" dataUsingEncoding:NSUTF8StringEncoding];
  NSData* two = [@"two" dataUsingEncoding:NSUTF8StringEncoding];
  XCTAssertTrue(jit::SavePairing(one));
  XCTAssertEqualObjects(jit::Pairing(), one);
  XCTAssertTrue(jit::SavePairing(two));
  XCTAssertEqualObjects(jit::Pairing(), two);
  XCTAssertTrue(jit::SavePairing(nil));
  XCTAssertNil(jit::Pairing());
  XCTAssertTrue(jit::SavePairing(nil));
  if (before) jit::SavePairing(before);
}

- (BOOL)wait:(BOOL (^)(void))condition {
  for (int i = 0; i < 300 && !condition(); ++i) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  return condition();
}

// The launcher announces itself, and a made-up iPhone (pairs_with_the_launcher in pairing/src/tests.rs)
// pairs with it: first with a wrong code, then with the right one.
- (void)testPairing {
  DevicePairing* pairing = DevicePairing.shared;
  [pairing start];
  XCTAssertTrue(pairing.phase == PairingPhase::kWaiting, @"%@", pairing.message);
  std::vector<uint16_t> ports;
  for (int i = 0; i < 5 && ports.empty(); ++i) ports = jit::LocalPorts("_remotepairing-pairable-host._tcp");
  XCTAssertEqual(ports.size(), 1u);
  [pairing cancel];
  XCTAssertTrue(pairing.phase == PairingPhase::kIdle);

  NSString* folder = Env("PAIRING_DIR");
  if (!folder) return;
  jit::SavePairing(nil);
  [pairing start];
  ports.clear();
  for (int i = 0; i < 5 && ports.empty(); ++i) ports = jit::LocalPorts("_remotepairing-pairable-host._tcp");
  XCTAssertEqual(ports.size(), 1u);
  if (ports.empty()) return;
  auto put = [&](NSString* name, NSString* text) {
    [text writeToFile:[folder stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
  };
  put(@"port", @(ports[0]).stringValue);
  XCTAssertTrue([self wait:^{ return BOOL(pairing.phase == PairingPhase::kCode); }]);
  __block NSString* hint = nil;
  id watch = [NSNotificationCenter.defaultCenter addObserverForName:kPairingChanged object:nil queue:nil usingBlock:^(NSNotification*) {
    if (pairing.phase == PairingPhase::kWaiting) hint = pairing.message;
  }];
  put(@"code1", pairing.code);
  XCTAssertTrue([self wait:^{ return BOOL(hint && pairing.phase == PairingPhase::kCode); }]);
  XCTAssertTrue([hint containsString:@"new code"]);
  [NSNotificationCenter.defaultCenter removeObserver:watch];
  put(@"code2", pairing.code);
  XCTAssertTrue([self wait:^{ return BOOL(pairing.phase == PairingPhase::kDone); }]);
  NSDictionary* file = [NSPropertyListSerialization propertyListWithData:jit::Pairing() ?: NSData.data options:0 format:nil error:nil];
  NSString* key = [folder stringByAppendingPathComponent:@"key"];
  XCTAssertTrue([self wait:^{ return [NSFileManager.defaultManager fileExistsAtPath:key]; }]);
  [NSThread sleepForTimeInterval:0.2];
  XCTAssertEqualObjects(file[@"public_key"], [NSData dataWithContentsOfFile:key]);
  XCTAssertEqual([file[@"private_key"] length], 32u);
  XCTAssertTrue(jit::LocalPorts("_remotepairing-pairable-host._tcp").empty());
  jit::SavePairing(nil);
}

- (NSString*)ask:(BOOL)enable {
  __block NSString* answer = nil;
  jit::AskHelper(enable, ^(NSString* problem) { answer = problem ?: @"fine"; });
  XCTAssertTrue([self wait:^{ return BOOL(answer != nil); }]);
  return answer;
}

// The second process starts, gets the pairing, this process and the ports, and answers. Its StikJIT is
// the made-up one in qa/helper.
- (void)testHelperProcess {
  jit::SavePairing(nil);
  XCTAssertTrue([[self ask:NO] containsString:@"Pair with this device"]);
  jit::SavePairing([@"good" dataUsingEncoding:NSUTF8StringEncoding]);
  XCTAssertEqualObjects([self ask:NO], @"fine");
  NSString* attached = [NSString stringWithFormat:@"attach %d at 49152, own process true", getpid()];
  XCTAssertEqualObjects([self ask:YES], attached);
  // A second question while one is open replaces it.
  __block int first = 0;
  jit::AskHelper(false, ^(NSString*) { ++first; });
  XCTAssertEqualObjects([self ask:NO], @"fine");
  XCTAssertEqual(first, 0);
  jit::SavePairing([@"stale" dataUsingEncoding:NSUTF8StringEncoding]);
  XCTAssertEqualObjects([self ask:YES], @"pairing: stale");
  jit::SavePairing(nil);
}

// The JIT tab next to the others.
- (void)testSettingsHaveJIT {
  UIViewController* settings = [NSClassFromString(@"LauncherSettings") new];
  [settings setValue:@2 forKey:@"firstTab"];
  UIWindow* window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene*)UIApplication.sharedApplication.connectedScenes.anyObject];
  window.frame = CGRectMake(0, 0, 667, 375);  // the smallest iPhone
  window.rootViewController = settings;
  window.hidden = NO;
  [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
  XCTAssertTrue([AllText(settings.view) containsString:@"real iPhone"]);
  UIView* done = Element(settings.view, @"settings.done");
  XCTAssertGreaterThanOrEqual(done.bounds.size.width, done.intrinsicContentSize.width);
  XCTAssertTrue(CGRectContainsRect(settings.view.bounds, [done convertRect:done.bounds toView:settings.view]));
  Shot(settings.view, @"jit-settings");
  window.hidden = YES;
}

// The game codes are listed before a folder is chosen and after.
- (void)testGameCodes {
  UIViewController* settings = [NSClassFromString(@"LauncherSettings") new];
  [settings setValue:@1 forKey:@"firstTab"];
  UIView* view = settings.view;
  view.frame = CGRectMake(0, 0, 852, 393);
  [view layoutIfNeeded];
  NSString* text = AllText(view);
  for (NSString* code in @[ @"CUSA00552", @"CUSA00554", @"CUSA00556", @"CUSA00557", @"CUSA00559" ]) {
    XCTAssertTrue([text containsString:code], @"%@", code);
  }
  Shot(view, @"game-codes");
}
@end
