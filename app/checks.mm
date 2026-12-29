#import "checks.h"
#import <Metal/Metal.h>
#import <mach/mach.h>
#import <os/proc.h>
#import <sys/mman.h>
#import <sys/sysctl.h>
#import <sys/utsname.h>
#import <UIKit/UIKit.h>

static const uint64_t kGB = 1ull << 30, kMB = 1ull << 20;
static NSString *const kKey = @"ramCheckMB"; // set while the RAM check runs, removed when it ends

static uint64_t Footprint() {
    task_vm_info_data_t i; mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&i, &n) == KERN_SUCCESS ? i.phys_footprint : 0;
}
static bool CanReserve(uint64_t size, int prot) {
    void *p = mmap(NULL, size, prot, MAP_ANON | MAP_PRIVATE, -1, 0);
    if (p == MAP_FAILED) return false;
    munmap(p, size);
    return true;
}
// Largest single reservation in GB, up to the 2048 GB the Mac engine asks for.
static uint64_t LargestReserve(int prot) {
    uint64_t lo = 0, hi = 2048;
    if (CanReserve(hi * kGB, prot)) return hi;
    while (hi - lo > 1) { uint64_t m = (lo + hi) / 2; (CanReserve(m * kGB, prot) ? lo : hi) = m; }
    return lo;
}

NSString *PreviousRunNote(void) {
    NSInteger mb = [NSUserDefaults.standardUserDefaults integerForKey:kKey];
    return mb > 0 ? [NSString stringWithFormat:@"iOS closed the last RAM check at %.1f GB", mb / 1024.0] : nil;
}

void RunChecks(void (^line)(NSString *, NSString *, int)) {
    struct utsname u; uname(&u);
    line(@"Device", [NSString stringWithFormat:@"%s, iOS %@", u.machine, UIDevice.currentDevice.systemVersion], 0);
    line(@"Physical RAM", [NSString stringWithFormat:@"%.1f GB", NSProcessInfo.processInfo.physicalMemory / (double)kGB], 0);

    uint64_t rw = LargestReserve(PROT_READ | PROT_WRITE), none = LargestReserve(PROT_NONE);
    // 64 GB is where PS4 user memory starts, so more than that keeps the original layout possible.
    line(@"Address space", [NSString stringWithFormat:@"%llu GB (reserve only: %llu GB)", rw, none], rw > 64 ? 1 : rw >= 24 ? 0 : -1);

    // The engine maps one physical range at two guest addresses.
    const size_t sz = 16 * kMB; const vm_size_t page = vm_page_size;
    uint8_t *a = (uint8_t *)mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
    uint8_t *b = (uint8_t *)mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
    bool alias = false;
    if (a != MAP_FAILED && b != MAP_FAILED) {
        a[0] = 1;
        vm_address_t t = (vm_address_t)b; vm_prot_t c, m;
        kern_return_t kr = vm_remap(mach_task_self(), &t, sz, 0, VM_FLAGS_FIXED | VM_FLAGS_OVERWRITE, mach_task_self(),
                                    (vm_address_t)a, FALSE, &c, &m, VM_INHERIT_NONE);
        a[page] = 77; alias = kr == KERN_SUCCESS && b[page] == 77;
        if (alias) { b[page + 1] = 78; alias = a[page + 1] == 78; }
    }
    line(@"Shared mapping", alias ? @"works" : @"failed", alias ? 1 : -1);

    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    line(@"GPU", dev ? dev.name : @"none", dev ? 0 : -1);
    if (dev) {
        line(@"Metal 4", [dev supportsFamily:(MTLGPUFamily)5002 /* Metal 4; not in the simulator SDK */] ? @"yes" : @"no (Metal 3 path)", 0);
        line(@"BC textures", dev.supportsBCTextureCompression ? @"yes" : @"no", dev.supportsBCTextureCompression ? 1 : -1);
        line(@"Largest GPU buffer", [NSString stringWithFormat:@"%.1f GB", dev.maxBufferLength / (double)kGB], 0);
        line(@"GPU working set", [NSString stringWithFormat:@"%.1f GB", dev.recommendedMaxWorkingSetSize / (double)kGB], 0);
        // Shader built from text on the device, writing game memory through the second mapping.
        NSError *e = nil;
        id<MTLLibrary> lib = [dev newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal;\n"
            "kernel void k(device uint *d [[buffer(0)]], uint i [[thread_position_in_grid]]) { d[i] = i * 3 + 1; }" options:nil error:&e];
        id<MTLComputePipelineState> ps = lib ? [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"k"] error:&e] : nil;
        line(@"Shader build on device", ps ? @"works" : (e.localizedDescription ?: @"failed"), ps ? 1 : -1);
        bool gpu = false;
        id<MTLBuffer> buf = (ps && alias) ? [dev newBufferWithBytesNoCopy:b length:sz options:MTLResourceStorageModeShared deallocator:nil] : nil;
        if (buf) {
            id<MTLCommandBuffer> cb = [[dev newCommandQueue] commandBuffer];
            id<MTLComputeCommandEncoder> en = [cb computeCommandEncoder];
            [en setComputePipelineState:ps]; [en setBuffer:buf offset:0 atIndex:0];
            [en dispatchThreads:MTLSizeMake(sz / 4, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
            [en endEncoding]; [cb commit]; [cb waitUntilCompleted];
            const uint32_t *r = (const uint32_t *)a; gpu = cb.status == MTLCommandBufferStatusCompleted;
            for (uint32_t i = 0; gpu && i < sz / 4; i += 4099) gpu = r[i] == i * 3 + 1;
        }
        line(@"GPU uses game memory", gpu ? @"works" : @"failed", gpu ? 1 : -1);
    }
    if (a != MAP_FAILED) munmap(a, sz);
    if (b != MAP_FAILED) munmap(b, sz);

    // RAM: fill until 350 MB are left, so iOS should not close the app.
    // On a Mac (PlayCover, Mac Catalyst) there is no iPhone limit, and filling memory would slow the whole computer.
    const bool mac = [NSFileManager.defaultManager fileExistsAtPath:@"/System/Library/CoreServices/Finder.app"];
    uint64_t left = mac ? 0 : os_proc_available_memory();
    if (!left) { line(@"Usable RAM", @"only measured on a real iPhone", 0); return; }
    line(@"RAM offered by iOS", [NSString stringWithFormat:@"%.2f GB", (left + Footprint()) / (double)kGB], 0);
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSMutableArray<NSValue *> *chunks = [NSMutableArray new];
    const size_t chunk = 64 * kMB; uint64_t seed = 88172645463325252ull;
    while (os_proc_available_memory() > 350 * kMB && chunks.count < 256) {
        uint64_t *p = (uint64_t *)mmap(NULL, chunk, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (p == MAP_FAILED) break;
        for (size_t i = 0; i < chunk / 8; i++) { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; p[i] = seed; } // incompressible
        [chunks addObject:[NSValue valueWithPointer:p]];
        [d setInteger:(NSInteger)(chunks.count * 64) forKey:kKey]; [d synchronize];
    }
    double got = Footprint() / (double)kGB;
    for (NSValue *v in chunks) munmap(v.pointerValue, chunk);
    [d removeObjectForKey:kKey]; [d synchronize];
    line(@"Usable RAM", [NSString stringWithFormat:@"%.2f GB filled without a crash", got], got >= 5.5 ? 1 : got >= 4.5 ? 0 : -1);
}
