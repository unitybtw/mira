#!/bin/bash
# Mira.app paketini oluşturur. Kullanım: scripts/build-app.sh [debug|release] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Mira.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Mira" "$APP/Contents/MacOS/Mira"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon-Dark.png "$APP/Contents/Resources/AppIcon-Dark.png"
cp Resources/AppIcon-Light.png "$APP/Contents/Resources/AppIcon-Light.png"

# Ad-hoc imza: yerelde çalıştırmak için yeterli. Dağıtım için Developer ID gerekir.
# Ad-hoc imzanın varsayılan kimliği her derlemede değişir; macOS da kamera/mikrofon/konum
# izinlerini her derlemede unutur. Kimliği paket kimliğine sabitlemek izinleri kalıcı kılar.
codesign --force --sign - --entitlements Resources/Mira.entitlements \
    -r='designated => identifier "dev.mira.browser"' "$APP" >/dev/null

echo "Hazır: $APP"
if [[ "${2:-}" == "--run" ]]; then
  open "$APP"
fi
