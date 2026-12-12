#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="KocStream"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

echo "1/4 Compiling Swift sources..."
swiftc \
  -O \
  -target arm64-apple-macosx13.0 \
  -import-objc-header "$PROJECT_DIR/Sources/VirtualDisplayBridge.h" \
  -framework AppKit \
  -framework SwiftUI \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework CoreMedia \
  -framework ScreenCaptureKit \
  -framework ApplicationServices \
  -framework ImageIO \
  -framework Network \
  -framework ServiceManagement \
  "$PROJECT_DIR"/Sources/*.swift \
  -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

echo "2/4 Generating AppIcon.icns..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
swift "$PROJECT_DIR/generate_icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "3/4 Bundling Info.plist and resources..."
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "4/4 Ad-hoc signing and installing to $INSTALL_PATH..."
codesign --force --deep --sign - "$APP_BUNDLE"

# Stop existing instance if running
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.3

rm -rf "$INSTALL_PATH"
cp -R "$APP_BUNDLE" "$INSTALL_PATH"

echo "Done! Installed at $INSTALL_PATH"
du -sh "$INSTALL_PATH"
