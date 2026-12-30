// Pairs with the iPhone or iPad this app runs on, without a computer (iOS 27 and later): the app
// announces itself as a computer on the local network, and the user picks it in Settings, Privacy &
// Security, Developer Mode. The pairing file is what jit.h needs.
#pragma once
#import <Foundation/Foundation.h>

enum class PairingPhase { kIdle, kWaiting, kCode, kDone, kFailed };

extern NSNotificationName const kPairingChanged;  // posted on the main thread

@interface DevicePairing : NSObject
@property(class, readonly) DevicePairing* shared;
@property(nonatomic, readonly) PairingPhase phase;
@property(nonatomic, readonly) NSString* code;     // while kCode
@property(nonatomic, readonly) NSString* message;  // the reason of kFailed, or a hint while kWaiting
@property(nonatomic, readonly) BOOL hurry;         // iOS gives this installation only about 30 s in the background
@property(class, readonly) NSString* name;         // "Pair with <name>" in Settings
- (void)start;
- (void)cancel;
@end
