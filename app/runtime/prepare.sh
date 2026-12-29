#!/bin/bash
# Build the iOS runtime kit from this project's compiled PS4Recomp tree, not from the Mac dylib.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="${1:-$here/../..}"
deps="${2:-$root/build-ios/deps}"
kit="${3:-$here/kit}"
objects="$root/build-ios"
source="$root/upstream/mac"
mkdir -p "$kit/include" "$kit/lib"
for f in avformat avcodec avutil swscale swresample freetype; do
    cp "$deps/lib/lib$f.a" "$kit/lib/"
done
# The emitter's entire bridge is this raw string, independent of the game's files.
python3 - "$source/pkg/emitter/asm_trampoline.go" "$kit/trampoline_arm64.s" <<'PY'
from pathlib import Path
import re, sys
src = Path(sys.argv[1]).read_text()
bridge = re.search(r"(?ms)^const trampolineAsm = `([^`]*)`", src)
if not bridge or "_recomp_enter_guest:" not in bridge[1]:
    raise SystemExit('Unexpected PS4Recomp bridge source')
Path(sys.argv[2]).write_text(bridge[1])
PY
xcrun --sdk iphoneos clang -target arm64-apple-ios18.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -c "$kit/trampoline_arm64.s" -o "$kit/trampoline.o"
cp "$source"/pkg/runtime/core/{ps4_sfo,ps4_game_key,recomp_context,recomp_program,recomp_runtime}.h "$kit/include/"
cp "$source/pkg/runtime/kernel/vfs/ps4_vfs.h" "$source/ios/ios_screen.h" "$kit/include/"
cp "$source/pkg/runtime/modules/libkernel/ps4_sysmodule.h" "$kit/include/"
cp "$source/LICENSE" "$kit/PS4Recomp-LICENSE"
if grep -q '^FAIL' "$objects/runtime/result.txt"; then echo "Fix the runtime build first" >&2; exit 1; fi
xcrun libtool -static -o "$kit/lib/libPS4Recomp.a" "$kit/trampoline.o" "$objects"/runtime/*.o "$objects"/link/atrac9/*.o
cp "$objects/gcn/libgcn_recompiler.a" "$objects"/spirv/*.a "$kit/lib/"
xcrun ranlib "$kit/lib/libPS4Recomp.a"
# The translator that runs in the app, and the engine functions translated games may call.
(
  cd "$source"
  modfile="$(mktemp -d)/go.mod"
  sed 's/^go 1.27.1$/go 1.26.0/' go.mod > "$modfile"; cp go.sum "$(dirname "$modfile")/"
  export GOTOOLCHAIN=local GOPROXY=off
  go run -mod=vendor -modfile="$modfile" ./cmd/host-symbols "$kit/host_symbols.c"
  sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
  CGO_ENABLED=1 GOOS=ios GOARCH=arm64 CC="$(xcrun --sdk iphoneos -f clang) -isysroot $sdk -target arm64-apple-ios18.0" \
    go build -mod=vendor -modfile="$modfile" -trimpath -ldflags='-s -w' -buildmode=c-archive -o "$kit/lib/libtranslate.a" ./cmd/translate
  rm -f "$kit/lib/libtranslate.h"
  rm -rf "$(dirname "$modfile")"
)
