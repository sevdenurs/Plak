#!/bin/bash
# Plak'ı Developer ID ile imzalar, Apple'a noter onayına (notarization) gönderir ve
# dağıtıma hazır dist/Plak.zip üretir. Bu zip'i açan kullanıcı Gatekeeper uyarısı görmez.
#
# Bir kez yapılacak hazırlık:
#   1) Xcode → Ayarlar → Hesaplar → takımı seç → Sertifikaları Yönet… → + → "Developer ID Application"
#   2) account.apple.com → Giriş ve Güvenlik → Uygulamaya Özel Parolalar → yeni parola oluştur
#   3) xcrun notarytool store-credentials plak-notary --apple-id <apple-id-e-postan> --team-id <TAKIM_ID>
#      (parola sorulunca 2. adımdaki parolayı yapıştır; Anahtar Zinciri'ne kaydedilir, depoya girmez)
#
# Kullanım: ./scripts/release.sh
#   Farklı bir notarytool profili için: NOTARY_PROFILE=ad ./scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

NOTARY_PROFILE="${NOTARY_PROFILE:-plak-notary}"
APP="build/Release/Plak.app"
WIDGET="$APP/Contents/PlugIns/PlakWidget.appex"
OUT="dist"
ZIP="$OUT/Plak.zip"

LINE=$(security find-identity -v -p codesigning | grep -m1 '"Developer ID Application: ') || true
if [ -z "$LINE" ]; then
    echo "✗ 'Developer ID Application' sertifikası bulunamadı. Betiğin başındaki 1. adıma bak."
    exit 1
fi
# Sertifika adla değil SHA-1 parmak iziyle seçilir: ad "Ş" gibi harfler içerince codesign adla bulamıyor.
IDENTITY=$(awk '{print $2}' <<<"$LINE")
TEAM_ID=$(sed -E 's/.*\(([A-Z0-9]{10})\)"$/\1/' <<<"$LINE")
echo "▸ İmza: $(cut -d'"' -f2 <<<"$LINE")"

if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "✗ '$NOTARY_PROFILE' adlı notarytool profili yok ya da çalışmıyor. Betiğin başındaki 2. ve 3. adımlara bak."
    exit 1
fi

echo "▸ Derleniyor…"
rm -rf "$APP" build/Release/PlakWidget.appex
xcodebuild -project Plak.xcodeproj -target Plak -configuration Release build -quiet \
    CODE_SIGN_IDENTITY="$IDENTITY" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    OTHER_CODE_SIGN_FLAGS="--timestamp"

echo "▸ İmza denetleniyor…"
codesign --verify --deep --strict "$APP"
for b in "$APP" "$WIDGET"; do
    info=$(codesign -dvv "$b" 2>&1)
    grep -q "Authority=Developer ID Application" <<<"$info" || { echo "✗ Developer ID ile imzalı değil: $b"; exit 1; }
    grep -q "flags=.*runtime" <<<"$info"                    || { echo "✗ Hardened Runtime kapalı: $b"; exit 1; }
    grep -q "^Timestamp=" <<<"$info"                         || { echo "✗ Güvenli zaman damgası yok: $b"; exit 1; }
    if codesign -d --entitlements - --xml "$b" 2>/dev/null | grep -q "get-task-allow"; then
        echo "✗ get-task-allow yetkisi var: $b"; exit 1
    fi
done

echo "▸ Apple'a noter onayına gönderiliyor (birkaç dakika sürebilir)…"
mkdir -p "$OUT"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
RESULT=$(xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)
STATUS=$(plutil -extract status raw - <<<"$RESULT")
SUBMISSION=$(plutil -extract id raw - <<<"$RESULT")
if [ "$STATUS" != "Accepted" ]; then
    echo "✗ Noter onayı reddedildi ($STATUS). Apple'ın raporu:"
    xcrun notarytool log "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE"
    exit 1
fi

echo "▸ Onay uygulamaya iliştiriliyor (staple)…"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute -vv "$APP"

# Onay iliştirilmiş uygulamayla zip'i yeniden oluştur
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

echo "✓ Hazır: $ZIP"
echo "  SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
