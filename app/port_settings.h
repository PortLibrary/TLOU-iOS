// Settings of the launcher. Every option here is one the PS4 engine reads when it starts.
#pragma once
#import <UIKit/UIKit.h>

namespace port_settings {
// Hands the saved options to the engine through its environment variables. Call before it starts.
void Apply();
NSArray<UIView*>* GraphicsRows();
NSArray<UIView*>* ControllerRows();
// Touch controls. kTouchChanged is posted when one of these changes.
extern NSString* const kTouchChanged;
double TouchOpacity();
double TouchSize();
bool TapToAim();
UIView* Row(NSString* title, NSString* detail, UIView* control);
UIView* Note(NSString* text);
}  // namespace port_settings
