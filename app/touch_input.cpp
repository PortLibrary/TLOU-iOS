#include "touch_input.h"

#include <algorithm>
#include <cmath>
#include <mutex>

namespace {

// The game reads the pad once a frame, so a quick tap could fall between two reads.
constexpr uint64_t kShortestPress = 60'000;
// A tap no read has seen yet waits this long for one, then it is too old to act on.
constexpr uint64_t kLongestWait = 250'000;

struct Button {
  bool held = false;
  bool seen = true;
  uint64_t pressed = 0;
  uint64_t released = 0;
};

std::mutex lock;
Button buttons[32];
uint8_t axes[4] = {128, 128, 128, 128};

uint8_t Axis(float value) {
  if (!std::isfinite(value)) return 128;
  value = std::clamp(value, -1.0f, 1.0f);
  return uint8_t(std::lround(128 + value * (value < 0 ? 128 : 127)));
}

template <typename Action>
void Each(uint32_t bits, Action action) {
  for (int i = 0; i < 32; ++i) {
    if (bits >> i & 1) action(buttons[i]);
  }
}

}  // namespace

void PortTouchPress(uint32_t button, uint64_t now) {
  std::lock_guard guard(lock);
  Each(button, [&](Button& b) {
    if (!b.held) b = {.held = true, .seen = false, .pressed = now, .released = 0};
  });
}

void PortTouchRelease(uint32_t button, uint64_t now) {
  std::lock_guard guard(lock);
  Each(button, [&](Button& b) {
    if (b.held) {
      b.held = false;
      b.released = now;
    }
  });
}

void PortTouchStick(bool right, float x, float y) {
  std::lock_guard guard(lock);
  axes[right ? 2 : 0] = Axis(x);
  axes[right ? 3 : 1] = Axis(y);
}

void PortTouchReset() {
  std::lock_guard guard(lock);
  std::fill(std::begin(buttons), std::end(buttons), Button{});
  std::fill(std::begin(axes), std::end(axes), uint8_t(128));
}

void PortTouchRead(uint64_t now, PortTouchState* out) {
  std::lock_guard guard(lock);
  uint32_t down = 0;
  for (int i = 0; i < 32; ++i) {
    Button& b = buttons[i];
    const bool lingering = !b.held && b.released &&
        (now < b.pressed + kShortestPress || (!b.seen && now < b.released + kLongestWait));
    if (b.held || lingering) {
      down |= 1u << i;
      b.seen = true;
    }
  }
  *out = {.buttons = down & ~uint32_t(PORT_PAD_SHAKE),
          .lx = axes[0], .ly = axes[1], .rx = axes[2], .ry = axes[3],
          .l2 = uint8_t(down & PORT_PAD_L2 ? 255 : 0),
          .r2 = uint8_t(down & PORT_PAD_R2 ? 255 : 0),
          .shake = (down & PORT_PAD_SHAKE) != 0};
}
