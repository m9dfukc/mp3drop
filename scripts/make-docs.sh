#!/bin/bash
# Regenerates the README images in docs/assets (already committed; only needed if the field's look changes).
# Requirements: Xcode Command Line Tools and ffmpeg (for the GIF). Both are only used here, not by the app.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="build/docs"
rm -rf "$WORK"
mkdir -p "$WORK/src" "$WORK/frames" docs/assets
cp Sources/{AutoDelete,DropField,Placement,Presets,Settings}.swift "$WORK/src/"
cp scripts/make-docs.swift "$WORK/src/main.swift"
# The drawing code is the app's own; only these drawing inputs are opened up so every state can be shown.
sed -i '' -E 's/private var (hoverZone|hoverTemporary|hovering)/var \1/' "$WORK/src/DropField.swift"
echo "mp3" > "$WORK/Demo Mix.mp3"

swiftc -O -swift-version 5 -module-cache-path build/ModuleCache -target arm64-apple-macos13.0 \
  -o "$WORK/make-docs" "$WORK"/src/*.swift
"$WORK/make-docs" "$WORK/frames" docs/assets/states.png "$PWD/$WORK/Demo Mix.mp3" -AppleLanguages "(en)" -AppleAccentColor 4

ffmpeg -loglevel error -y -framerate 15 -i "$WORK/frames/f%04d.png" -filter_complex \
  "crop=iw:ih-80:0:0,scale=1080:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
  docs/assets/demo.gif
ls -l docs/assets
