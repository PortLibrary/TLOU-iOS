// JIT on an iPhone or iPad: an app may run code it made itself only while a debugger is attached.
// From iOS 27 on, the launcher attaches one by itself: it pairs with the iPhone it runs on
// (device_pairing.h), and its helper process (jit-helper) uses that pairing.
#pragma once
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <vector>

namespace jit {
enum class Support {
  kBuiltIn,    // the launcher can turn JIT on
  kMac,        // not needed
  kOldSystem,  // before iOS 27 another app has to do it
  kNoHelper,   // the sideloading tool removed the helper
  kSimulator,
};
Support GetSupport();
// A debugger is attached and answers the calls of recomp_program.c.
bool Attached();

// The pairing file is a key to this iPhone. It is kept in this app's Keychain, on this device only.
NSData* Pairing();
bool SavePairing(NSData* file);  // nil removes it

// An app reaches its own iPhone's debug service only through a VPN that hands 10.7.0.1 back to it.
enum class Loopback { kOff, kNoAnswer, kOtherVPN, kConnected };
Loopback CheckLoopback(const char* address = "10.7.0.1", bool vpn = true);  // takes up to a second
// The ports of this device's own Bonjour services of a type. Takes up to two seconds.
std::vector<uint16_t> LocalPorts(const char* type);

// Asks the helper to attach to this app, or only to check that it could. Call on the main thread,
// with the app in front. done gets nil or the problem; with enable it comes after the debugger has
// left again, so watch Attached() too. A second call while one runs only replaces done.
void AskHelper(bool enable, void (^done)(NSString* problem));
}  // namespace jit
