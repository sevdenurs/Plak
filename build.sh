#!/bin/bash
# Plak'ı (menü çubuğu yardımcısı + masaüstü widget'ı) derler ve ~/Applications'a kurar.
#   ./build.sh               → derle + kur + başlat
#   ./build.sh --no-install  → sadece build/Release/Plak.app oluştur
set -euo pipefail
cd "$(dirname "$0")"

# Not: Uygulama klasörünün adı ASCII olmalı. Ş/Ç gibi harfler içeren bir yolda macOS widget uzantısını
# LaunchServices veritabanında bulamıyor (Unicode NFC/NFD uyuşmazlığı) ve widget galeride çıkmıyor.
PRODUCT="build/Release/Plak.app"
DEST="$HOME/Applications/Plak.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if [ ! -f App/AppIcon.icns ]; then
    echo "▸ İkon üretiliyor…"
    mkdir -p build
    rm -rf build/AppIcon.iconset
    swift scripts/make_icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o App/AppIcon.icns
fi

echo "▸ Derleniyor…"
xcodebuild -project Plak.xcodeproj -target Plak -configuration Release build -quiet

if [ "${1:-}" = "--no-install" ]; then
    echo "✓ Hazır: $PRODUCT"
    exit 0
fi

echo "▸ Kuruluyor…"
pkill -x Plak 2>/dev/null && sleep 1 || true
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$PRODUCT" "$DEST"

# Widget galerisinde çift görünmesin diye derleme klasöründeki kopyaları sistemden sil
for built in "$PRODUCT" build/Release/PlakWidget.appex; do
    "$LSREGISTER" -u "$built" >/dev/null 2>&1 || true
    rm -rf "$built"
done
"$LSREGISTER" -f -R "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/PlakWidget.appex" 2>/dev/null || true

open "$DEST"
echo "✓ Kuruldu ve başlatıldı: $DEST"
echo "  Widget'ı eklemek için: masaüstüne sağ tıkla → Widget'ları Düzenle… → Plak"
