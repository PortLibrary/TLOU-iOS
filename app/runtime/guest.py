"""Compile PS4Recomp's generated ARM64 game files for UIKit, using the existing engine ABI."""
import concurrent.futures
from pathlib import Path
import re
import subprocess
import sys

src, kit, out = map(Path, sys.argv[1:])
out.mkdir(parents=True, exist_ok=True)
if (kit/'trampoline_arm64.s').read_bytes() != (src/'trampoline_arm64.s').read_bytes():
    sys.exit('Use game files emitted by the same version of PS4Recomp.')
if (src/'guest_image.bin').stat().st_size < 1:
    sys.exit('Empty guest_image.bin')
chunks = sorted(src.glob('code_[0-9]*.s'))
if not chunks:
    sys.exit('No compiled ARM64 chunks')
files = [src/'dispatch.c', src/'guest_modules.c']
for chunk in chunks:
    files.extend((chunk, src/(chunk.stem+'_reg.c')))
if (src/'guest_modules_synth.s').exists():
    files.append(src/'guest_modules_synth.s')

# Preserve the emitter's actual TLS layout, process parameters, module startup,
# entry point and arguments. UIKit owns the app lifetime and the selected VFS root.
runner = (src/'main.c').read_text()
start = runner.index('    // Static TLS first:')
end = runner.index('    printf("[ps4-recomp] Execution complete.', start)
body = runner[start:end]
if any(body.count(call) != 1 for call in ('recomp_init_tls_modules(', 'recomp_init_process_param(',
       'recomp_modules_start_preloaded(', 'recomp_setup_entry_args(', 'recomp_enter_guest(')):
    sys.exit('Unrecognized generated startup sequence')
if 'exit(' in body or not re.search(r'recomp_enter_guest\(ctx, \(uint64_t\)fn_0x[0-9a-f]+\);', body):
    sys.exit('Expected a generated ARM64 entry point')
if 'recomp_register_guest_modules();' not in (src/'dispatch.c').read_text():
    sys.exit('Expected module registration from dispatch.c')
host = out/'guest_entry.c'
host.write_text('''#include "recomp_runtime.h"
#include "ps4_sysmodule.h"
extern void recomp_enter_guest(GuestContext*, uint64_t);
extern void recomp_init_dispatch_table(void);
int tlou_run_guest(const char *image) {
    char name[] = "/app0/eboot.bin";
    int argc = 1;
    char *argv[] = {name, NULL};
    recomp_init_dispatch_table();
    GuestContext *ctx = recomp_init_runtime_file(image, 0, name);
    if (!ctx) return 1;
''' + body + '''
    recomp_free_runtime(ctx);
    return 0;
}
''')
files.append(host)
sdk = subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'], text=True).strip()
compiler = subprocess.check_output(['xcrun','--sdk','iphoneos','-f','clang'], text=True).strip()
def compile_source(file):
    output = out/(file.name+'.o')
    subprocess.run([compiler,'-target','arm64-apple-ios18.0','-mcpu=apple-m1','-isysroot',sdk,
                    '-I',kit/'include','-DRECOMP_ARM64_ASM=1','-ffp-contract=off',
                    '-fvisibility=hidden','-O2','-c',file,'-o',output], check=True)
    return output
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
    objects = list(pool.map(compile_source,files))
(out/'objects.list').write_text(''.join(str(path.resolve())+'\n' for path in objects))
subprocess.run(['xcrun','libtool','-static','-o',out/'guest.a','-filelist',out/'objects.list'], check=True)
