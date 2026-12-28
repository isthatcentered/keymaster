#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Kover.app"
INSTALL_PATH="/Applications/Kover.app"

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

echo "==> Assembling Kover.app..."
cp "$BIN_DIR/Kover" "$APP_BUNDLE/Contents/MacOS/Kover"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/Kover"

cp "$BIN_DIR/kover-helper" "$BUILD_DIR/kover-helper"

echo "==> Ad-hoc signing..."
codesign --force --sign - --identifier dev.kover.kanata-helper "$BUILD_DIR/kover-helper"
codesign --force --deep --sign - --identifier dev.kover.app "$APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Installing to $INSTALL_PATH..."
    rm -rf "$INSTALL_PATH"
    cp -R "$APP_BUNDLE" "$INSTALL_PATH"
    echo "==> Installed $INSTALL_PATH"
else
    echo "==> Built $APP_BUNDLE (pass --install to copy to $INSTALL_PATH)"
fi
