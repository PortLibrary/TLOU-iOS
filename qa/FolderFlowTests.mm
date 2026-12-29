#import <XCTest/XCTest.h>
#import "../app/launcher.h"
#import "../app/game_folder.h"
#import "../app/fps_counter.h"
#import "../app/port_settings.h"
#include <stdlib.h>

@interface UIViewController (LauncherReview)
- (void)displayGame:(const GameCheck&)check;
- (void)endIntro;
- (void)openFolderDetails;
@end

static UIView* Element(UIView* root, NSString* name) {
  if ([root.accessibilityIdentifier isEqual:name]) return root;
  for (UIView* child in root.subviews) {
    UIView* found = Element(child, name);
    if (found) return found;
  }
  return nil;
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
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.count, 3u);
  XCTAssertEqual(((UIStackView*)select.superview).arrangedSubviews.firstObject, select);
  XCTAssertFalse(started);
  [view layoutIfNeeded];
  for (UIButton* b in @[ button, select ]) {
    XCTAssertGreaterThanOrEqual(b.bounds.size.height, 44);
    XCTAssertTrue(CGRectContainsRect(view.bounds, [b convertRect:b.bounds toView:view]));
  }
  XCTAttachment* empty = [XCTAttachment attachmentWithImage:
    [[[UIGraphicsImageRenderer alloc] initWithBounds:view.bounds] imageWithActions:^(UIGraphicsImageRendererContext* ctx) {
      [view.layer renderInContext:ctx.CGContext];
    }]];
  empty.name = @"Choose Game Folder";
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

static NSString* Env(const char* name) { const char* v = getenv(name); return v ? @(v) : nil; }

- (void)testGraphicsPresets {
  NSUserDefaults* prefs = NSUserDefaults.standardUserDefaults;
  for (NSString* key in prefs.dictionaryRepresentation) if ([key hasPrefix:@"Port."]) [prefs removeObjectForKey:key];
  XCTAssertEqual(port_settings::GraphicsPreset(), port_settings::RecommendedPreset());
  port_settings::SetGraphicsPreset(0);
  port_settings::Apply();
  XCTAssertEqual(port_settings::GraphicsPreset(), 0);
  XCTAssertEqualObjects(Env("PS4_FPS_LIMIT"), @"30");
  XCTAssertEqualObjects(Env("PS4_UPSCALE"), @"off");
  XCTAssertEqualObjects(Env("PS4_MAX_ANISO"), @"1");
  XCTAssertEqualObjects(Env("PS4_GNM_TEX_CACHE_MB"), @"512");
  XCTAssertEqualObjects(Env("PS4_GNM_GPU_BUDGET_MB"), @"2500");
  XCTAssertEqualObjects(Env("PS4_NEO_MODE"), @"0");
  port_settings::SetGraphicsPreset(2);
  port_settings::Apply();
  XCTAssertEqualObjects(Env("PS4_FPS_LIMIT"), @"60");
  XCTAssertEqualObjects(Env("PS4_UPSCALE"), @"metalfx");
  XCTAssertNil(Env("PS4_MAX_ANISO"));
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

// Without the engine a good folder is named, and the reason PLAY is off is not blamed on it.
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
  XCTAssertTrue([((UILabel*)Element(view, @"game.detail")).text containsString:@"no game engine"]);
  XCTAssertTrue([((UIButton*)Element(view, @"game.folder")).accessibilityLabel hasPrefix:@"Change"]);
  UIView* details = Element(view, @"game.details");
  XCTAssertFalse(details.hidden);
  XCTAssertTrue(CGRectContainsRect(view.bounds, [details convertRect:details.bounds toView:view]));
}
@end
