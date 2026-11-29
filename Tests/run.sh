#!/bin/bash
# Güvenlik ve YouTube Music entegrasyon testlerini derler ve çalıştırır.
# Uygulamayı başlatmaz; YouTube Music için 127.0.0.1'de sahte bir th-ch sunucusu açar.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
PORT=$(( 30000 + RANDOM % 20000 ))
SERVER_PID=""
cleanup() {
    [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null || true
    rm -rf "$WORK"
    # Test programının tercih alanını temizle
    defaults delete plak-tests >/dev/null 2>&1 || true
    rm -f "$HOME/Library/Preferences/plak-tests.plist"
}
trap cleanup EXIT

echo "▸ Çeviriler denetleniyor…"
python3 -I Tests/check_strings.py

echo "▸ Testler derleniyor…"
swiftc -parse-as-library -swift-version 5 -o "$WORK/plak-tests" \
    Tests/SecurityTests.swift Shared/NowPlayingState.swift \
    App/ArtworkStore.swift App/MusicSources.swift App/YouTubeMusicSource.swift
# Ekran metinleri Türkçe çeviriyle denensin diye kataloğu test programının yanına derle (tr.lproj, en.lproj)
xcrun xcstringstool compile Shared/Localizable.xcstrings --output-directory "$WORK" >/dev/null

python3 -I Tests/fake_ytm.py "$PORT" &
SERVER_PID=$!
# Sahte sunucu cevap verene kadar bekle (en fazla ~10 sn)
for _ in $(seq 1 100); do
    curl -s -o /dev/null "http://127.0.0.1:$PORT/_log" && break
    sleep 0.1
done

"$WORK/plak-tests" "$PORT" -AppleLanguages "(tr)"
