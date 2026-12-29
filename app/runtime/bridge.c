// SPDX-License-Identifier: GPL-2.0-or-later
#include "ps4_sfo.h"
#include "recomp_runtime.h"

extern void tlou_read_sfo_header(void);
extern void recomp_enter_guest(GuestContext*, uint64_t);

// Only a copy of the fixed-size PSF header crosses the bridge. The guest function
// was recompiled from emit_sfo.go at build time and returns two uint64_t fields.
// This leaf function needs neither a process-wide VM nor runtime signal handlers.
bool RuntimeReadHeader(const uint8_t *data, size_t size, uint32_t *entry_count) {
    Ps4SfoContext sfo = {0};
    if (!entry_count || size < 20 || !ps4_sfo_load_memory(&sfo, data, size)) return false;
    uint8_t memory[512] __attribute__((aligned(16))) = {0};
    GuestContext guest = {0};
    guest.mem_base = memory;
    guest.mem_size = sizeof(memory);
    guest.fs_base = 32;
    guest.rdi = 256;
    guest.rsp = sizeof(memory) - 8;
    guest.mxcsr = 0x1f80;
    GuestContext *ctx = &guest;
    memcpy(memory + guest.fs_base + RECOMP_TCB_CTX_SLOT, &ctx, sizeof(ctx));
    memcpy(memory + guest.rdi, data, 20);
    recomp_enter_guest(&guest, (uintptr_t)tlou_read_sfo_header);
    bool ok = guest.rax == 0x46535000u && guest.rdx == sfo.entries_count &&
              guest.rsp == sizeof(memory);
    if (ok) *entry_count = (uint32_t)guest.rdx;
    ps4_sfo_free(&sfo);
    return ok;
}
