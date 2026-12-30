#!/bin/bash
# What the launcher needs to turn JIT on by itself: the pairing library (pairing/, Rust) and the
# StikJIT framework. Needs rustup with the targets aarch64-apple-ios and aarch64-apple-ios-sim.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; KIT="$ROOT/app/runtime/kit"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/build-ios/pairing}" IPHONEOS_DEPLOYMENT_TARGET=18.0
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$ROOT=."
# By full path: another Rust earlier in PATH has no iPhone libraries.
cargo="$(rustup which cargo --toolchain "${RUST:-stable}")" RUSTC="$(rustup which rustc --toolchain "${RUST:-stable}")"
export RUSTC
# No home folder in the C parts either.
export CFLAGS="-ffile-prefix-map=$HOME=~"
cd "$ROOT/pairing"
for to in aarch64-apple-ios:lib aarch64-apple-ios-sim:lib-sim; do
  "$cargo" build --release --locked --target "${to%%:*}"
  mkdir -p "$KIT/${to##*:}"
  cp "$CARGO_TARGET_DIR/${to%%:*}/release/libtlou_pairing.a" "$KIT/${to##*:}/"
done
if [ ! -s "$KIT/Frameworks/StikJIT.framework/StikJIT" ]; then
  zip="$ROOT/build-ios/StikJIT-1.9.0.zip"; mkdir -p "${zip%/*}" "$KIT/Frameworks"
  curl -fL --retry 3 -o "$zip" https://github.com/StikDebug/StikJIT/releases/download/1.9.0/StikJIT.xcframework.zip
  echo "806664393770c68e75f2b6429955bfdd88cfaad09fec2ba70f8ed615ff90c060  $zip" | shasum -a 256 --check --status ||
    { echo "Wrong checksum: $zip" >&2; exit 1; }
  from="$(mktemp -d)"; unzip -q "$zip" -d "$from"
  cp -R "$(find "$from" -type d -path '*ios-arm64/StikJIT.framework' | head -1)" "$KIT/Frameworks/"
  rm -rf "$from"
fi
echo "Ready: $KIT"
