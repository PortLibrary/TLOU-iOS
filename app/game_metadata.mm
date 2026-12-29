#import "game_metadata.h"

#include <cstring>
#include <string_view>

#if TLOU_PS4RECOMP
extern "C" bool RuntimeReadHeader(const uint8_t*, size_t, uint32_t*);
#endif

namespace {
uint32_t U32(const uint8_t* p) { return p[0] | p[1] << 8 | p[2] << 16 | uint32_t(p[3]) << 24; }
uint16_t U16(const uint8_t* p) { return uint16_t(p[0] | p[1] << 8); }
}  // namespace

GameMetadata ReadGameMetadata(NSData* data) {
  const auto* d = static_cast<const uint8_t*>(data.bytes);
  const uint64_t size = data.length;
  if (size < 20 || memcmp(d, "\0PSF", 4) != 0) return {};
  const uint64_t keys = U32(d + 8), table = U32(d + 12);
#if TLOU_PS4RECOMP
  uint32_t entries = 0;
  if (!RuntimeReadHeader(d, size, &entries)) return {};
  const uint64_t count = entries;
#else
  const uint64_t count = U32(d + 16);
#endif
  if (count > 4096 || 20 + count * 16 > keys || keys >= table || table > size) return {};

  GameMetadata fields;
  for (uint64_t i = 0; i < count; ++i) {
    const uint8_t* entry = d + 20 + i * 16;
    if (U16(entry + 2) != 0x0204) continue;
    const uint64_t key = keys + U16(entry), value = table + U32(entry + 12), length = U32(entry + 4);
    if (key >= table || value > size || length > size - value || length > 4096) continue;
    const char* name = reinterpret_cast<const char*>(d + key);
    const std::string_view field(name, strnlen(name, table - key));
    const char* text = reinterpret_cast<const char*>(d + value);
    const size_t n = strnlen(text, length);
    if (field == "TITLE_ID") fields.titleID.assign(text, n);
    else if (field == "APP_VER") fields.version.assign(text, n);
  }
  return fields;
}
