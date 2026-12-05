#!/bin/bash
#
# Builds Cydia's .deb from a built .app and the root helper.
#
#   Packaging/build-deb.sh path/to/Cydia.app path/to/cydia-helper
#
# Needs dpkg-deb (on macOS: brew install dpkg) and an app built for a device
# (Xcode › Product › Archive, or the .app from an IPA you unzipped).
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="${1:-$ROOT/build/Cydia.app}"
HELPER_PATH="${2:-$ROOT/build/cydia-helper}"
VERSION="${VERSION:-1.0.0}"
STAGE="$ROOT/build/deb-root"

if [ ! -d "$APP_PATH" ]; then
    echo "No app at $APP_PATH. Build Cydia for a device first." >&2
    exit 1
fi

if [ ! -f "$HELPER_PATH" ]; then
    echo "No helper at $HELPER_PATH. Run Packaging/build-helper.sh first." >&2
    exit 1
fi

rm -rf "$STAGE"
# A rootless jailbreak mounts its root filesystem read-only and installs every
# package under /var/jb, so the paths in the .deb start with var/jb; the same
# paths a rootful package would carry, one level down.
mkdir -p "$STAGE/var/jb/Applications" "$STAGE/var/jb/usr/libexec" \
    "$STAGE/var/jb/Library/LaunchDaemons" "$STAGE/DEBIAN"

cp -R "$APP_PATH" "$STAGE/var/jb/Applications/Cydia.app"
cp "$HELPER_PATH" "$STAGE/var/jb/usr/libexec/cydia-helper"
chmod 0755 "$STAGE/var/jb/usr/libexec/cydia-helper" "$STAGE/var/jb/Applications/Cydia.app/Cydia"
chmod -R a+rX "$STAGE/var/jb/Applications/Cydia.app"
cp "$ROOT/Packaging/com.saurik.Cydia.helper.plist" "$STAGE/var/jb/Library/LaunchDaemons/"
cp "$ROOT/Packaging/control" "$STAGE/DEBIAN/control"
cp "$ROOT/Packaging/postinst" "$STAGE/DEBIAN/postinst"
cp "$ROOT/Packaging/prerm" "$STAGE/DEBIAN/prerm"
chmod 0755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/prerm"

# The app and its helper need the entitlements Sileo and Zebra carry
# (platform-application, no sandbox) or iOS keeps them sandboxed and unable to
# run dpkg. ldid applies them to a copy of the Xcode signature.
if command -v ldid >/dev/null 2>&1; then
    ldid -S"$ROOT/Packaging/app.entitlements.plist" "$STAGE/var/jb/Applications/Cydia.app/Cydia"
    ldid -S"$ROOT/Packaging/helper/entitlements.plist" "$STAGE/var/jb/usr/libexec/cydia-helper"
    chmod 0755 "$STAGE/var/jb/usr/libexec/cydia-helper" "$STAGE/var/jb/Applications/Cydia.app/Cydia"
else
    echo "warning: ldid not found. The .deb will install a sandboxed Cydia:" >&2
    echo "         sign both with Packaging/app.entitlements.plist and" >&2
    echo "         Packaging/helper/entitlements.plist before installing it." >&2
fi

sed -i.bak "s/^Version:.*/Version: $VERSION/" "$STAGE/DEBIAN/control"
rm -f "$STAGE/DEBIAN/control.bak"

mkdir -p "$ROOT/build"
dpkg-deb --root-owner-group -Zxz -b "$STAGE" "$ROOT/build/Cydia_${VERSION}_iphoneos-arm64.deb"

echo "Built $ROOT/build/Cydia_${VERSION}_iphoneos-arm64.deb"
