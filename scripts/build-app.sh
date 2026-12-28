#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Keymaster.app"
INSTALL_PATH="/Applications/Keymaster.app"

echo "==> Building release binary..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> Generating AppIcon.icns..."
rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Assembling Keymaster.app..."
cp "$BIN_DIR/Keymaster" "$APP_BUNDLE/Contents/MacOS/Keymaster"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/Keymaster"

cp "$BIN_DIR/keymaster-helper" "$BUILD_DIR/keymaster-helper"

echo "==> Ad-hoc signing..."
codesign --force --sign - --identifier dev.keymaster.helper "$BUILD_DIR/keymaster-helper"
codesign --force --deep --sign - --identifier dev.keymaster.app "$APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Installing to $INSTALL_PATH..."
    rm -rf "$INSTALL_PATH"
    cp -R "$APP_BUNDLE" "$INSTALL_PATH"
    echo "==> Installed $INSTALL_PATH"
else
    echo "==> Built $APP_BUNDLE (pass --install to copy to $INSTALL_PATH)"
fi
