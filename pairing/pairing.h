// SPDX-License-Identifier: GPL-2.0-or-later
// Pairing with the iPhone this app runs on (iOS 27 and later). See src/lib.rs.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct Pairing Pairing;

// Opens a port for the iPhone to connect to. name is what Settings shows. identity is any text that
// stays the same for this installation: the iPhone then replaces its earlier pairing with the app.
// NULL if no port could be opened.
Pairing* pairing_open(const char* name, const char* identity);
uint16_t pairing_port(const Pairing* pairing);
// What to announce over Bonjour: the service's name, and its TXT record in DNS form. Both return the
// length, or 0 if it does not fit.
size_t pairing_service_name(const Pairing* pairing, char* text, size_t size);
size_t pairing_txt(const Pairing* pairing, uint8_t* record, size_t size);

enum { kPairingDone, kPairingStopped, kPairingFailed };
typedef struct PairingEvents {
  void* context;
  // The code to type on the iPhone; NULL when that attempt ended without a pairing, and the next one
  // may start.
  void (*code)(void* context, const char* code);
  // The finished pairing file, and the iPhone's name.
  void (*paired)(void* context, const uint8_t* file, size_t size, const char* device);
} PairingEvents;
// Waits until an iPhone has paired or pairing_stop is called. The events come on this thread.
int pairing_wait(const Pairing* pairing, PairingEvents events);
// From any thread, also before pairing_wait.
void pairing_stop(const Pairing* pairing);
// After pairing_wait has returned.
void pairing_close(Pairing* pairing);

#ifdef __cplusplus
}
#endif
