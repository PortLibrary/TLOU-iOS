// Settings of the launcher. Every option here is one the PS4 engine reads when it starts.
#pragma once
#import <UIKit/UIKit.h>

// Runs its action at once for VoiceOver, Voice Control and other assistive presses, which otherwise
// arrive as an imitated touch that the launcher's own run loop can miss.
@interface LauncherButton : UIButton
@end

namespace port_settings {
// Hands the saved options to the engine through its environment variables. Call before it starts.
void Apply();
// What Apply handed over.
bool ShowFPS();
int FrameRate();  // the most frames a second the game may draw
NSArray<UIView*>* GraphicsRows();
// Graphics presets: 0 Low, 1 Balanced, 2 High; -1 when the options match none of them.
int GraphicsPreset();
void SetGraphicsPreset(int preset);
int RecommendedPreset();  // from this device's memory
NSArray<UIView*>* ControllerRows();
// Touch controls. kTouchChanged is posted when one of these changes.
extern NSString* const kTouchChanged;
bool HideTouchWhenIdle();
double TouchOpacity();
double TouchSize();
bool TapToAim();
UIView* Row(NSString* title, NSString* detail, UIView* control);
UIView* Note(NSString* text);
}  // namespace port_settings
