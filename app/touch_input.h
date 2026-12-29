// What the touch controls hold down, in the form the PS4 engine reads a pad.
// The screen writes from the main thread and the game reads from its own.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Same bits as the engine's ORBIS_PAD_BUTTON_ values.
enum {
  PORT_PAD_L3 = 0x0002,
  PORT_PAD_R3 = 0x0004,
  PORT_PAD_OPTIONS = 0x0008,
  PORT_PAD_UP = 0x0010,
  PORT_PAD_RIGHT = 0x0020,
  PORT_PAD_DOWN = 0x0040,
  PORT_PAD_LEFT = 0x0080,
  PORT_PAD_L2 = 0x0100,
  PORT_PAD_R2 = 0x0200,
  PORT_PAD_L1 = 0x0400,
  PORT_PAD_R1 = 0x0800,
  PORT_PAD_TRIANGLE = 0x1000,
  PORT_PAD_CIRCLE = 0x2000,
  PORT_PAD_CROSS = 0x4000,
  PORT_PAD_SQUARE = 0x8000,
  PORT_PAD_TOUCH_PAD = 0x100000,
  PORT_PAD_SHAKE = 0x40000000,  // not a pad button: shaking the controller
};

typedef struct PortTouchState {
  uint32_t buttons;  // without PORT_PAD_SHAKE
  uint8_t lx, ly, rx, ry;  // 0 left/up, 128 center, 255 right/down
  uint8_t l2, r2;
  bool shake;
} PortTouchState;

// Times are microseconds of any clock that only moves forward.
void PortTouchPress(uint32_t button, uint64_t now_us);
void PortTouchRelease(uint32_t button, uint64_t now_us);
// x and y in -1..1, y down.
void PortTouchStick(bool right, float x, float y);
// Lets everything go at once, for when the app goes to the background.
void PortTouchReset(void);
void PortTouchRead(uint64_t now_us, PortTouchState* out);

#ifdef __cplusplus
}
#endif
