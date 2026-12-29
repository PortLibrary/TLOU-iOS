// PS4 buttons and sticks on the screen. They write to touch_input.h.
#pragma once
#import <UIKit/UIKit.h>

@interface TouchControls : UIView
// While on, dragging moves a control instead of pressing it.
@property(nonatomic) BOOL arranging;
// Lets every control go.
- (void)releaseAll;
- (void)resetLayout;
@end

// A full screen to try the controls and move them.
UIViewController* MakeTouchTest();
