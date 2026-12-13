#!/bin/zsh
# Packs build/VideoPlayer.app into build/VideoPlayer-<version>.dmg (drag-to-Applications layout).
set -e
cd "$(dirname "$0")/.."
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
OUT="build/VideoPlayer-$VERSION.dmg"
STAGE=$(mktemp -d)
cp -R build/VideoPlayer.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -volname "Video Player" -srcfolder "$STAGE" -ov -format UDZO -imagekey zlib-level=9 "$OUT" >/dev/null
rm -rf "$STAGE"
echo "Created $OUT ($(du -h "$OUT" | cut -f1))"
