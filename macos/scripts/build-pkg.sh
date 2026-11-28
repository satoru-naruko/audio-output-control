#!/bin/bash
# Builds the app and the macOS installer package:
#   macos/installer/Output/AudioOutputControl-<version>-macOS-x86_64.pkg
# Usage: bash macos/scripts/build-pkg.sh
# Optional env:
#   VERSION                 version (default 1.0.0)
#   DEVELOPER_ID_APP        "Developer ID Application: ..." (app signature)
#   DEVELOPER_ID_INSTALLER  "Developer ID Installer: ..."   (pkg signature)
set -euo pipefail

MACOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$MACOS_DIR"

export VERSION="${VERSION:-1.0.0}"
APP_NAME="AudioOutputControl"
BUNDLE_ID="io.github.satoru-naruko.AudioOutputControl"
BUILD_DIR="$MACOS_DIR/build"
WORK="$BUILD_DIR/pkg"
OUTPUT_DIR="$MACOS_DIR/installer/Output"
OUTPUT="$OUTPUT_DIR/$APP_NAME-$VERSION-macOS-x86_64.pkg"

# 1. The app bundle.
bash "$MACOS_DIR/scripts/build-app.sh"

# 2. Component packages.
echo "=== Building component packages ==="
rm -rf "$WORK"
mkdir -p "$WORK/root/Applications" "$OUTPUT_DIR"
ditto "$BUILD_DIR/$APP_NAME.app" "$WORK/root/Applications/$APP_NAME.app"
chmod 755 installer/scripts/app/* installer/scripts/login/*

# Without this, Installer may "upgrade" a copy of the app found elsewhere
# (e.g. in build/) instead of installing into /Applications.
pkgbuild --analyze --root "$WORK/root" "$WORK/component.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/component.plist"

pkgbuild --root "$WORK/root" \
    --component-plist "$WORK/component.plist" \
    --scripts installer/scripts/app \
    --identifier "$BUNDLE_ID" \
    --version "$VERSION" \
    --install-location / \
    "$WORK/$APP_NAME-app.pkg"

# Optional "start at login" choice: scripts only, writes the user's LaunchAgent.
pkgbuild --nopayload \
    --scripts installer/scripts/login \
    --identifier "$BUNDLE_ID.login" \
    --version "$VERSION" \
    "$WORK/$APP_NAME-login.pkg"

# 3. Product archive (bilingual UI, choices, OS/arch checks).
echo "=== Building installer ==="
sed -e "s/@VERSION@/$VERSION/g" -e "s/@BUNDLE_ID@/$BUNDLE_ID/g" \
    installer/distribution.xml > "$WORK/distribution.xml"

SIGN_ARGS=()
if [ -n "${DEVELOPER_ID_INSTALLER:-}" ]; then
    SIGN_ARGS=(--sign "$DEVELOPER_ID_INSTALLER")
fi

rm -f "$OUTPUT"
productbuild --distribution "$WORK/distribution.xml" \
    --resources installer/resources \
    --package-path "$WORK" \
    ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} \
    "$OUTPUT"

echo "=== Done: $OUTPUT ==="
