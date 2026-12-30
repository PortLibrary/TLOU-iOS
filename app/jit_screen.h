// The steps that let the launcher turn JIT on by itself (jit.h): pair once, connect the loopback.
#pragma once
#import <UIKit/UIKit.h>
#import "device_pairing.h"
#import "jit.h"

struct JITState {
  jit::Support support = jit::Support::kSimulator;
  bool paired = false;
  PairingPhase phase = PairingPhase::kIdle;
  NSString* code = nil;
  NSString* message = nil;
  bool hurry = false;
  jit::Loopback loopback = jit::Loopback::kOff;
  bool clash = false;    // Clash Mi is installed
  bool profile = false;  // and its loopback has worked here
  bool checking = false;
  NSString* result = nil;  // of the last check; empty when all is well
};

// Clash Mi with the AppleJr Loopback profile, the way to the iPhone's own debug service.
namespace loopback_app {
bool Installed();
bool Used();  // it has worked here
void NoteWorked();
void Open();  // the App Store, its profile or its connection, whichever comes next
NSString* OpenTitle(bool installed = Installed(), bool used = Used());
}  // namespace loopback_app

@interface JITPanel : UIStackView
- (void)show:(const JITState&)state;
@end

// For a screen of its own; the settings have the panel as a tab.
UIViewController* MakeJITScreen();
