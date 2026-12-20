#!/bin/bash
# Simgeyi yeniden üretir: Resources/AppIcon.icns ve Resources/AppIcon-1024.png
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
swift scripts/make-icon.swift "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$TMP/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon-1024.png
rm -rf "$TMP"
echo "Hazır: Resources/AppIcon.icns"
