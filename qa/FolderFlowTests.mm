#import <XCTest/XCTest.h>
#import "../app/launcher.h"
#import "../app/game_folder.h"

@interface UIViewController (LauncherReview)
- (void)displayGame:(const GameCheck&)check;
- (void)endIntro;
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
      [NSPredicate predicateWithFormat:@"text CONTAINS 'eboot.bin'"] evaluatedWithObject:detail handler:nil];
  [self waitForExpectations:@[initial] timeout:5];
  XCTAssertFalse(button.hidden);
  XCTAssertFalse(button.enabled);
  XCTAssertTrue(select.enabled);
  XCTAssertTrue([detail.text containsString:@"data.psarc"]);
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
@end
