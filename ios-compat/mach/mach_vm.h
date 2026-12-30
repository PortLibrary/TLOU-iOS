#pragma once
// The iOS SDK blocks <mach/mach_vm.h>. On arm64 the vm_* calls take 64-bit addresses, so they do the same job.
#include <mach/mach.h>
#include <mach/vm_map.h>
#define mach_vm_remap(t, a, s, m, f, st, sa, c, cp, mp, i) \
    vm_remap((t), (vm_address_t *)(a), (vm_size_t)(s), (m), (f), (st), (vm_address_t)(sa), (c), (cp), (mp), (i))
#define mach_vm_allocate(t, a, s, f) vm_allocate((t), (vm_address_t *)(a), (vm_size_t)(s), (f))
#define mach_vm_deallocate(t, a, s) vm_deallocate((t), (vm_address_t)(a), (vm_size_t)(s))
#define mach_vm_protect(t, a, s, m, p) vm_protect((t), (vm_address_t)(a), (vm_size_t)(s), (m), (p))
#define mach_vm_region(t, a, s, f, i, n, o) vm_region_64((t), (vm_address_t *)(a), (vm_size_t *)(s), (f), (i), (n), (o))
#define mach_vm_region_recurse(t, a, s, d, i, n) vm_region_recurse_64((t), (vm_address_t *)(a), (vm_size_t *)(s), (d), (i), (n))
#define mach_vm_read_overwrite(t, a, s, d, o) vm_read_overwrite((t), (vm_address_t)(a), (vm_size_t)(s), (vm_address_t)(d), (vm_size_t *)(o))
#define mach_vm_page_range_query(t, a, s, d, c) KERN_NOT_SUPPORTED
#define mach_vm_map(t, a, s, m, f, o, off, c, cp, mp, i) \
    vm_map((t), (vm_address_t *)(a), (vm_size_t)(s), (vm_address_t)(m), (f), (o), (vm_offset_t)(off), (c), (cp), (mp), (i))
