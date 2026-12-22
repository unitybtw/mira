#!/bin/bash
# Mira.app paketini oluşturur. Kullanım: scripts/build-app.sh [debug|release] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"

# SwiftPM ikili dosyaya SDK sürümü olarak en düşük macOS sürümünü (15.4) yazıyor. macOS da uygulamayı
# "eski" sayıp Liquid Glass yerine eski görünümle çalıştırıyor. Gerçekte kullanılan SDK'yı yazarız.
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
swift build -c "$CONFIG" -Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_OS" -Xlinker "$SDK_VERSION"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Mira.app"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
STAGED_APP="$STAGE/Mira.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
cp "$BIN_DIR/Mira" "$STAGED_APP/Contents/MacOS/Mira"
cp Resources/Info.plist "$STAGED_APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$STAGED_APP/Contents/Resources/AppIcon.icns"
cp Resources/AppIcon-Dark.png "$STAGED_APP/Contents/Resources/AppIcon-Dark.png"
cp Resources/AppIcon-Light.png "$STAGED_APP/Contents/Resources/AppIcon-Light.png"

# Ad-hoc imza: yerelde çalıştırmak için yeterli. Dağıtım için Developer ID gerekir.
# Ad-hoc imzanın varsayılan kimliği her derlemede değişir; macOS da kamera/mikrofon/konum
# izinlerini her derlemede unutur. Kimliği paket kimliğine sabitlemek izinleri kalıcı kılar.
# iCloud/FileProvider senkronlu klasörlerde (Desktop/Documents) FinderInfo çakışmaması için
# paket geçici klasörde imzalanıp build/ altına taşınır.
xattr -cr "$STAGED_APP"
codesign --force --sign - --entitlements Resources/Mira.entitlements \
    -r='designated => identifier "dev.mira.browser"' "$STAGED_APP" >/dev/null

mkdir -p build
rm -rf "$APP"
mv "$STAGED_APP" "$APP"

echo "Hazır: $APP"
if [[ "${2:-}" == "--run" ]]; then
  open "$APP"
fi
