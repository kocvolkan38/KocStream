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

echo "2/4 Generating AppIcon.icns from AppIconSource.png..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
SRC_ICON="$PROJECT_DIR/Resources/AppIconSource.png"
mkdir -p "$ICONSET"
sips -z 16 16     "$SRC_ICON" --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -z 64 64     "$SRC_ICON" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$SRC_ICON" --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_512x512.png"    >/dev/null
sips -z 1024 1024 "$SRC_ICON" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "3/4 Bundling Info.plist and resources..."
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/MenuBarIcon.png" "$APP_BUNDLE/Contents/Resources/MenuBarIcon.png"
cp "$PROJECT_DIR/Resources/HeaderLogo.png" "$APP_BUNDLE/Contents/Resources/HeaderLogo.png"

echo "4/4 Ad-hoc signing and installing to $INSTALL_PATH..."
codesign --force --deep --sign - "$APP_BUNDLE"

# Stop existing instance if running
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.3

rm -rf "$INSTALL_PATH"
cp -R "$APP_BUNDLE" "$INSTALL_PATH"

echo "Done! Installed at $INSTALL_PATH"
du -sh "$INSTALL_PATH"
