#!/bin/bash
# Builds build/AudioOutputControl.app (Intel / x86_64).
# Usage: bash macos/scripts/build-app.sh
# Requires: Xcode or the Command Line Tools (xcode-select --install), macOS 14.4+ SDK.
# Optional env:
#   VERSION           app version (default 1.0.0)
#   DEVELOPER_ID_APP  "Developer ID Application: ..." identity; ad-hoc signed when unset
set -euo pipefail

MACOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$MACOS_DIR"

VERSION="${VERSION:-1.0.0}"
ARCH="x86_64"
APP_NAME="AudioOutputControl"
BUILD_DIR="$MACOS_DIR/build"
APP="$BUILD_DIR/$APP_NAME.app"

echo "=== Building $APP_NAME $VERSION ($ARCH, release) ==="
swift build -c release --arch "$ARCH"
BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"

echo "=== Assembling $APP ==="
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
sed "s/@VERSION@/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
cp -R Resources/en.lproj Resources/ja.lproj "$APP/Contents/Resources/"
cp scripts/uninstall.sh "$APP/Contents/Resources/uninstall.sh"
chmod 755 "$APP/Contents/Resources/uninstall.sh"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "=== Icon ==="
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

if ! lipo -info "$APP/Contents/MacOS/$APP_NAME" | grep -q "$ARCH"; then
    echo "error: binary is not $ARCH" >&2
    exit 1
fi

echo "=== Signing ==="
if [ -n "${DEVELOPER_ID_APP:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "$APP"
else
    # Ad-hoc signature: enough to run locally and for the audio-capture
    # permission, but Gatekeeper will not trust a downloaded copy.
    codesign --force --sign - "$APP"
fi
codesign --verify --verbose=1 "$APP"

echo "=== Done: $APP ==="
