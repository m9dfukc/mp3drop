#!/bin/bash
# Builds build/MP3Drop.app – a self-contained app with LAME statically linked.
# Requirements: Xcode Command Line Tools (xcode-select --install). Nothing else, nothing global.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-1.1.1}"
MIN_MACOS="13.0"
APP="build/MP3Drop.app"

./scripts/build-lame.sh

echo "Compiling MP3Drop…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -module-cache-path build/ModuleCache \
  -target "arm64-apple-macos$MIN_MACOS" \
  -import-objc-header Sources/Bridging.h \
  -Xcc -Ivendor/lame/include \
  -Lvendor/lame/lib -lmp3lame \
  -framework AppKit -framework AudioToolbox -framework ServiceManagement \
  -o "$APP/Contents/MacOS/MP3Drop" \
  Sources/*.swift

sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp vendor/lame/COPYING "$APP/Contents/Resources/LAME-COPYING.txt"

# Ad-hoc signature (required on Apple Silicon). No developer account needed.
codesign --force --sign - --timestamp=none "$APP"

echo "Built $APP ($(du -sh "$APP" | cut -f1))"
