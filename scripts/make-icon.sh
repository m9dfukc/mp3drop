#!/bin/bash
# Regenerates Resources/AppIcon.icns (already committed; only needed if you change the design).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -module-cache-path build/ModuleCache scripts/make-icon.swift -o build/make-icon
build/make-icon Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
