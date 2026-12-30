#!/bin/bash
# Puts the JIT helper, with the made-up StikJIT, into the simulator app that Xcode is building.
set -euo pipefail
helper="$TARGET_BUILD_DIR/$WRAPPER_NAME/PlugIns/JITHelper.appex"; mkdir -p "$helper"
cd "$SRCROOT"; tmp="$(mktemp -d)"; sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
compile=(env -u SDKROOT xcrun --sdk iphonesimulator swiftc -target arm64-apple-ios18.0-simulator -sdk "$sdk" -parse-as-library -swift-version 5)
"${compile[@]}" -emit-module -emit-library -static -module-name StikJIT -emit-module-path "$tmp/StikJIT.swiftmodule" helper/StikJIT.swift -o "$tmp/libStikJIT.a"
"${compile[@]}" -application-extension -module-name JITHelper -I "$tmp" -L "$tmp" -lStikJIT -Xlinker -e -Xlinker _NSExtensionMain \
  ../app/jit-helper/JITHelper.swift -o "$helper/JITHelper"
cp ../app/jit-helper/Info.plist "$helper/"
plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$helper/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
  plutil -replace "$key" -string "$(plutil -extract "$key" raw ../app/Info.plist)" "$helper/Info.plist"
done
codesign -s - -f "$helper"; rm -rf "$tmp"
