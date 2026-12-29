// Host test of touch_input.cpp. The button values are compared with the engine's own header.
#include "../touch_input.h"
#include <atomic>
#include <cmath>
#include <cstdio>
#include <thread>
extern "C" {
#include "ps4_pad_map.h"
}
static_assert(PORT_PAD_CROSS == PS4_PADMAP_CROSS && PORT_PAD_CIRCLE == PS4_PADMAP_CIRCLE && PORT_PAD_SQUARE == PS4_PADMAP_SQUARE &&
  PORT_PAD_TRIANGLE == PS4_PADMAP_TRIANGLE && PORT_PAD_L1 == PS4_PADMAP_L1 && PORT_PAD_R1 == PS4_PADMAP_R1 && PORT_PAD_L2 == PS4_PADMAP_L2 &&
  PORT_PAD_R2 == PS4_PADMAP_R2 && PORT_PAD_L3 == PS4_PADMAP_L3 && PORT_PAD_R3 == PS4_PADMAP_R3 && PORT_PAD_OPTIONS == PS4_PADMAP_OPTIONS &&
  PORT_PAD_UP == PS4_PADMAP_UP && PORT_PAD_DOWN == PS4_PADMAP_DOWN && PORT_PAD_LEFT == PS4_PADMAP_LEFT && PORT_PAD_RIGHT == PS4_PADMAP_RIGHT &&
  PORT_PAD_TOUCH_PAD == PS4_PADMAP_TOUCH_PAD);
static int bad = 0;
static void Check(bool ok, const char* what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); bad += !ok; }
static PortTouchState At(uint64_t ms) { PortTouchState s; PortTouchRead(ms * 1000, &s); return s; }
int main() {
  PortTouchState s = At(1);
  Check(!s.buttons && s.lx == 128 && s.ly == 128 && s.rx == 128 && s.ry == 128 && !s.l2 && !s.r2 && !s.shake, "at rest");
  PortTouchPress(PORT_PAD_CROSS, 100'000); PortTouchPress(PORT_PAD_R2, 100'000);
  s = At(5000); Check(s.buttons == (PORT_PAD_CROSS | PORT_PAD_R2) && s.r2 == 255 && !s.l2, "held together, R2 fully pulled");
  PortTouchRelease(PORT_PAD_CROSS, 5'000'000); s = At(5001); Check(s.buttons == PORT_PAD_R2, "one let go, the other stays");
  PortTouchReset(); Check(!At(5002).buttons, "reset lets go at once");
  PortTouchPress(PORT_PAD_SQUARE, 6'000'000); Check(At(6001).buttons, "seen"); PortTouchRelease(PORT_PAD_SQUARE, 6'002'000);
  Check(At(6030).buttons && !At(6061).buttons, "a tap lasts 60 ms");
  PortTouchPress(PORT_PAD_SQUARE, 7'000'000); PortTouchRelease(PORT_PAD_SQUARE, 7'005'000);
  Check(At(7150).buttons && !At(7160).buttons, "a tap between slow frames is read once");
  PortTouchPress(PORT_PAD_SQUARE, 8'000'000); PortTouchRelease(PORT_PAD_SQUARE, 8'005'000);
  Check(!At(9000).buttons, "an old tap is dropped");
  PortTouchPress(PORT_PAD_SHAKE, 10'000'000); s = At(10001); Check(s.shake && !s.buttons, "shake is not a button"); PortTouchReset();
  PortTouchStick(false, -1, -1); PortTouchStick(true, 1, 1); s = At(11000);
  Check(s.lx == 0 && s.ly == 0 && s.rx == 255 && s.ry == 255, "stick ends");
  PortTouchStick(false, NAN, 9); PortTouchStick(true, 0, -INFINITY); s = At(11001);
  Check(s.lx == 128 && s.ly == 255 && s.rx == 128 && s.ry == 128, "bad stick values are safe"); PortTouchReset();
  std::atomic<bool> stop{false}; int seen = 0;
  std::thread game([&] { uint64_t t = 20'000'000; while (!stop) { PortTouchState p; PortTouchRead(t++, &p); seen += p.buttons != 0; } });
  for (int i = 0; i < 200000; ++i) { PortTouchPress(PORT_PAD_L1, 20'000'000 + i); PortTouchStick(true, i % 3 - 1, 0); PortTouchRelease(PORT_PAD_L1, 20'000'000 + i); }
  stop = true; game.join(); Check(true, "two threads"); return bad;
}
