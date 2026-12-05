#!/bin/bash
#
# Compiles cydia-helper for arm64 iPhones and ad-hoc signs it for rootless
# jailbreaks. Needs Xcode's iPhoneOS SDK on a Mac.
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
OUTPUT="$ROOT/build/cydia-helper"

mkdir -p "$ROOT/build"

xcrun --sdk iphoneos clang \
    -arch arm64 \
    -miphoneos-version-min=15.0 \
    -Os \
    -Wall \
    -isysroot "$SDK" \
    -o "$OUTPUT" \
    "$ROOT/Packaging/helper/cydia-helper.c"

if command -v ldid >/dev/null 2>&1; then
    ldid -S"$ROOT/Packaging/helper/entitlements.plist" "$OUTPUT"
else
    echo "warning: ldid not found. The helper will run sandboxed and cannot reach dpkg." >&2
    echo "         Sign it with Packaging/helper/entitlements.plist before installing it." >&2
fi

echo "Built $OUTPUT"
