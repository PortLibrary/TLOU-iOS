#!/bin/bash
# device builds the PS4Recomp-linked IPA. sim uses the portable metadata reader.
set -euo pipefail; cd "$(dirname "$0")"; K=$1
case "$K" in device|sim) ;; *) echo "Usage: bash build.sh device|sim" >&2; exit 2;; esac
if [ "$K" = sim ]; then SDK=iphonesimulator; T=arm64-apple-ios18.0-simulator; PF=iPhoneSimulator; else SDK=iphoneos; T=arm64-apple-ios18.0; PF=iPhoneOS; fi
sdkroot="$(xcrun --sdk "$SDK" --show-sdk-path)"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
A=out/$K/Payload/TLOU.app
objects="out/$K/objects"
kit=runtime/kit
if [[ "$K" = device && ! -s "$kit/lib/libPS4Recomp.a" ]]; then
  echo "Missing iOS runtime. Run scripts/build-libs.sh first." >&2; exit 1
fi
rm -rf "out/$K"
mkdir -p "$A" "$objects"
runtime_flags=(runtime/player.mm)
if [[ "$K" = device ]]; then
  source runtime/link-flags.sh
  xcrun --sdk iphoneos clang -target "$T" -isysroot "$sdkroot" -O2 -I"$kit/include" -c runtime/bridge.c -o "$objects/bridge.o"
  xcrun --sdk iphoneos clang -target "$T" -isysroot "$sdkroot" -c runtime/sfo_header.s -o "$objects/sfo_header.o"
  runtime_flags+=(runtime/player.mm "$objects/bridge.o" "$objects/sfo_header.o")
  if [[ -n "${TLOU_GUEST_DIR:-}" ]]; then
    case "${TLOU_GAME_ID:-}" in CUSA00552|CUSA00557) ;; *) echo "Specify the matching TLOU_GAME_ID" >&2; exit 2;; esac
    python3 runtime/guest.py "$TLOU_GUEST_DIR" "$kit" "$objects"
    runtime_flags+=("-DTLOU_GAME_ID=\"$TLOU_GAME_ID\"" -Xlinker -force_load -Xlinker "$objects/guest.a")
    cp "$TLOU_GUEST_DIR/guest_image.bin" "$A/"
  else
    xcrun --sdk iphoneos clang -target "$T" -isysroot "$sdkroot" -O2 -I"$kit/include" -c "$kit/host_symbols.c" -o "$objects/host_symbols.o"
    runtime_flags+=("$objects/host_symbols.o" "$kit/lib/libtranslate.a" -lresolv)
  fi
fi
xcrun --sdk $SDK clang++ -target $T -isysroot "$(xcrun --sdk $SDK --show-sdk-path)" -std=c++20 -fobjc-arc -O2 -Wall -Wno-vla-extension \
  *.mm *.cpp "${runtime_flags[@]}" -framework UIKit -framework Foundation -framework Metal -framework CoreGraphics -framework QuartzCore -framework GameController -framework UniformTypeIdentifiers -o "$A/TLOU"
cp icon/AppIcon*.png Info.plist "$A/"; plutil -insert CFBundleSupportedPlatforms -json "[\"$PF\"]" "$A/Info.plist"
if [ "$K" = sim ]; then codesign -s - -f "$A"; else
  codesign -s - -f --entitlements App.entitlements --generate-entitlement-der "$A"
  name="TLOU-Launcher-$version"
  [[ -n "${TLOU_GUEST_DIR:-}" ]] || name="$name-runtime"
  rm -f "out/$name.ipa"
  (cd "out/$K" && zip -qry "../$name.ipa" Payload)
fi
