#!/bin/bash
# Builds the libraries and the engine for iPhone. No game files are needed.
# Logs go to build-ios/logs. JOBS sets the compiler jobs per library (default 3).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; B="$ROOT/build-ios"; S="$ROOT/upstream/mac"
JOBS="${JOBS:-3}"; SDK="$(xcrun --sdk iphoneos --show-sdk-path)"; CC="$(xcrun --sdk iphoneos -f clang)"
T=arm64-apple-ios18.0; MAP="-ffile-prefix-map=$ROOT=."
[ -d "$S" ] || { echo "Run scripts/setup.sh first." >&2; exit 1; }
mkdir -p "$B/src" "$B/logs" "$B/deps"; cd "$B/src"

fetch() { # url sha256
  local f="${1##*/}"
  [ -f "$f" ] || curl -fL --retry 3 -o "$f" "$1"
  echo "$2  $f" | shasum -a 256 --check --status || { echo "Wrong checksum: $f" >&2; return 1; }
  [ -d "${f%.tar.xz}" ] || tar xf "$f"
}
ios_cmake() { # source build extra...
  local from="$1" to="$2"; shift 2
  cmake -G Ninja -S "$from" -B "$to" -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="$MAP" -DCMAKE_CXX_FLAGS="$MAP" "$@"
}
ffmpeg() {
  fetch https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.xz 464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c
  cd ffmpeg-8.1.2
  ./configure --prefix="$B/deps" --target-os=darwin --arch=arm64 --enable-cross-compile \
    --cc="$CC" --sysroot="$SDK" --extra-cflags="-target $T" --extra-ldflags="-target $T" \
    --disable-autodetect --disable-network --disable-programs --disable-doc --disable-debug \
    --disable-avdevice --disable-avfilter --disable-shared --enable-static --enable-pic \
    --disable-everything --enable-avformat --enable-avcodec --enable-avutil --enable-swscale \
    --enable-swresample --enable-protocol=file --enable-demuxer=mov,mpegts,mpegps,h264,hevc,aac,mp3,wav \
    --enable-parser=h264,hevc,aac,aac_latm,mpegaudio,ac3 \
    --enable-decoder=h264,hevc,aac,aac_latm,ac3,eac3,mp3,atrac9,pcm_s16le
  make -j"$JOBS"; make install
}
freetype() {
  fetch https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz 93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5
  ios_cmake freetype-2.15.0 "$B/freetype" -DCMAKE_INSTALL_PREFIX="$B/deps" -DBUILD_SHARED_LIBS=OFF \
    -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_HVF=ON
  cmake --build "$B/freetype" -j "$JOBS"; cmake --install "$B/freetype"
}
gcn() {
  ios_cmake "$S/3rdparty/gcn-recompiler" "$B/gcn" -DGCN_BUILD_MSL=ON -DGCN_BUILD_TOOLS=OFF
  cmake --build "$B/gcn" -j "$JOBS" --target gcn_recompiler
}
spirv() {
  ios_cmake "$S/3rdparty/spirv-cross" "$B/spirv" -DSPIRV_CROSS_CLI=OFF -DSPIRV_CROSS_ENABLE_TESTS=OFF
  cmake --build "$B/spirv" -j "$JOBS"
}
names=(ffmpeg freetype gcn spirv); pids=()
# Each library runs in its own shell so that "set -e" stops it at the first error.
for n in "${names[@]}"; do ( set -e; "$n" ) > "$B/logs/$n.log" 2>&1 & pids+=($!); done
bad=0; for i in 0 1 2 3; do if wait "${pids[$i]}"; then echo "ok   ${names[$i]}"; else echo "FAIL ${names[$i]}, see build-ios/logs/${names[$i]}.log"; bad=1; fi; done
[ "$bad" = 0 ] || exit 1
cd "$S"
bash ios/build-runtime.sh
if grep -q '^FAIL' "$B/runtime/result.txt"; then exit 1; fi
bash ios/link-check.sh > "$B/logs/link.log" 2>&1 || { tail "$B/logs/link.log" >&2; exit 1; }
bash "$ROOT/app/runtime/prepare.sh" "$ROOT"
echo "Ready: app/runtime/kit"
