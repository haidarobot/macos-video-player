#!/bin/zsh
# Builds build/VideoPlayer.app (universal arm64 + x86_64). Needs only Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64 --arch x86_64
BIN=".build/out/Products/Release/VideoPlayer"
[ -f "$BIN" ] || BIN=".build/apple/Products/Release/VideoPlayer"
APP="build/VideoPlayer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
if [ ! -f Resources/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset; mkdir -p build/AppIcon.iconset
  swift scripts/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built $APP"
