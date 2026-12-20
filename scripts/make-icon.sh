#!/bin/bash
# Simgeleri yeniden üretir:
# - Resources/AppIcon.icns, Resources/AppIcon-1024.png, Resources/AppIcon-Dark.png (koyu mod)
# - Resources/AppIcon-Light.png (açık mod / siyah-beyaz)
# - website/assets/icon.png ve favicon.png
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"

swift scripts/make-icon.swift "$TMP/AppIcon.iconset" dark
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$TMP/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon-1024.png
cp "$TMP/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon-Dark.png

swift scripts/make-icon.swift Resources/AppIcon-Light.png light

if [[ -d website/assets ]]; then
  cp "$TMP/AppIcon.iconset/icon_256x256.png" website/assets/icon.png
  cp "$TMP/AppIcon.iconset/icon_32x32@2x.png" website/assets/favicon.png
fi

rm -rf "$TMP"
echo "Hazır: Resources/AppIcon.icns, AppIcon-Dark.png ve AppIcon-Light.png"
