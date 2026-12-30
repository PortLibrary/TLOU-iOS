// PS4 buttons and sticks on the screen. They write to touch_input.h.
#pragma once
#import <UIKit/UIKit.h>

@interface TouchControls : UIView
// While on, dragging moves a control instead of pressing it.
@property(nonatomic) BOOL arranging;
// While on, and unless the player turned it off in Settings, the controls fade out after `idleTime` seconds
// without a touch. A touch anywhere brings them back: on a stick it also moves the stick, elsewhere it does
// nothing else, so that nobody presses a button they cannot see.
@property(nonatomic) BOOL hidesWhenIdle;
@property(nonatomic) NSTimeInterval idleTime;  // 5
@property(nonatomic, readonly) BOOL faded;
// Lets every control go.
- (void)releaseAll;
- (void)resetLayout;
@end

// A full screen to try the controls and move them.
UIViewController* MakeTouchTest();
