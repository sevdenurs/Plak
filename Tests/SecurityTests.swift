// Güvenlik ve YouTube Music entegrasyon testleri. Çalıştırmak için: ./Tests/run.sh
// Uygulamayı başlatmaz, müzik uygulamalarına dokunmaz; YouTube Music için sahte bir yerel sunucu kullanır.
import AppKit

@main
struct Harness {
    @MainActor static var failures = 0
    static let port = Int(CommandLine.arguments[1])!

    @MainActor static func check(_ ok: Bool, _ message: String) {
        print(ok ? "  ✓" : "  ✗", message)
        if !ok { failures += 1 }
    }

    @MainActor static func waitUntil(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition() && Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    static func server(_ method: String, _ path: String) async -> Any? {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        req.httpMethod = method
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    @MainActor static func main() async {
        print("Kapak adresi doğrulama")
        let sp = SpotifySource.artworkHosts
        check(ArtworkStore.validatedURL("https://i.scdn.co/image/ab67", allowedHosts: sp) != nil, "Spotify https kabul")
        check(ArtworkStore.validatedURL("http://i.scdn.co/image/ab67", allowedHosts: sp)?.scheme == "https", "http → https yükseltilir")
        check(ArtworkStore.validatedURL("file:///etc/passwd", allowedHosts: sp) == nil, "file: reddedilir")
        check(ArtworkStore.validatedURL("data:image/png;base64,AAAA", allowedHosts: sp) == nil, "data: reddedilir")
        check(ArtworkStore.validatedURL("https://evil.com/x.jpg", allowedHosts: sp) == nil, "yabancı alan adı reddedilir")
        check(ArtworkStore.validatedURL("https://scdn.co.evil.com/x", allowedHosts: sp) == nil, "sonek hilesi reddedilir")
        check(ArtworkStore.validatedURL("https://evilscdn.co/x", allowedHosts: sp) == nil, "önek hilesi reddedilir")
        check(ArtworkStore.validatedURL("https://u:p@i.scdn.co/x", allowedHosts: sp) == nil, "kullanıcı:şifre içeren adres reddedilir")
        check(ArtworkStore.validatedURL("https://127.0.0.1/x", allowedHosts: sp) == nil, "yerel IP reddedilir")
        check(ArtworkStore.validatedURL("https://lh3.googleusercontent.com/a", allowedHosts: YouTubeMusicSource.artworkHosts) != nil, "YouTube kapak alan adı kabul")

        print("Kapak dosya adı (yol geçişi)")
        check(Shared.isValidArtworkName("artwork-1A2B3C4D.jpg"), "geçerli ad kabul")
        check(!Shared.isValidArtworkName("../../.ssh/id_rsa"), "klasör dışı reddedilir")
        check(!Shared.isValidArtworkName("artwork-../../x.jpg"), "artwork- ile başlayan geçiş reddedilir")
        check(!Shared.isValidArtworkName("artwork-a/b.jpg"), "eğik çizgi reddedilir")
        var evil = NowPlayingState()
        evil.artworkFile = "../../../../etc/passwd"
        check(Shared.artworkURL(for: evil) == nil, "artworkURL kötü adı yok sayar")

        print("Resim doğrulama (diske yazmadan önce)")
        check(ArtworkStore.saveThumbnail(Data("GIF89a\u{1}\u{0}\u{1}\u{0}".utf8)) == nil, "GIF reddedilir")
        check(ArtworkStore.saveThumbnail(Data(repeating: 0x41, count: 1000)) == nil, "resim olmayan veri reddedilir")
        check(ArtworkStore.saveThumbnail(Data()) == nil, "boş veri reddedilir")

        print("Eski durum dosyası uyumluluğu")
        let old = #"{"player":"playing","duration":200,"position":10,"capturedAt":0,"helperPID":1,"helperRunning":true,"title":"x"}"#
        let decoded = try? JSONDecoder().decode(NowPlayingState.self, from: Data(old.utf8))
        check(decoded != nil && decoded?.source == nil, "source alanı olmayan eski dosya okunur")
        check(decoded?.displayTitle == "x", "başlık metni")

        print("Ekran metinleri (run.sh Türkçe çeviriyle çalıştırır)")
        var stopped = NowPlayingState()
        stopped.player = .stopped
        stopped.source = .appleMusic
        check(stopped.displaySubtitle == "Apple Music'te bir şarkı aç", "Türkçe ek: \(stopped.displaySubtitle)")
        stopped.source = .spotify
        check(stopped.displaySubtitle == "Spotify'da bir şarkı aç", "Türkçe ek: \(stopped.displaySubtitle)")
        var closed = NowPlayingState()
        closed.source = .youtubeMusic
        check(closed.displayTitle == "YouTube Music kapalı", "yer tutuculu çeviri: \(closed.displayTitle)")
        closed.source = nil
        check(closed.displayTitle == "Müzik uygulaması kapalı", "iç içe çeviri: \(closed.displayTitle)")

        print("YouTube Music (sahte th-ch sunucusu, port \(port))")
        UserDefaults.standard.set(port, forKey: "youtubeMusicPort")
        UserDefaults.standard.removeObject(forKey: "youtubeMusicToken")
        let yt = YouTubeMusicSource(appRunning: { true })
        var changes = 0
        yt.onChange = { changes += 1 }
        yt.setPolling(true)

        await waitUntil(3) { yt.connection == .needsAuthorization }
        check(yt.connection == .needsAuthorization, "anahtar yokken durum: izin gerekiyor (\(yt.connection))")

        yt.connect()
        await waitUntil(3) { yt.connection == .connected }
        check(yt.connection == .connected, "Bağlan → bağlı")
        let saved = UserDefaults.standard.string(forKey: "youtubeMusicToken")
        check(saved?.split(separator: ".").count == 3, "anahtar kaydedildi")

        await waitUntil(3) { if case .snapshot(let s) = yt.read() { return s.title != nil } else { return false } }
        if case .snapshot(let s) = yt.read() {
            check(s.title == "Test Şarkı" && s.artist == "Test Sanatçı" && s.album == "Test Albüm", "şarkı bilgisi okundu")
            check(s.player == .playing && s.duration == 215 && s.position >= 42 && s.position < 46, "durum/süre/konum (\(s.position))")
            check(s.trackID == "vid123" && s.artworkKey == "https://lh3.googleusercontent.com/abc", "kimlik ve kapak adresi")
        } else {
            check(false, "şarkı okunamadı")
        }
        check(changes > 0, "değişiklik bildirimi geldi")

        yt.perform(.next)
        try? await Task.sleep(for: .milliseconds(400))
        let log = (await server("GET", "/_log") as? [[String: Any]]) ?? []
        let next = log.last { ($0["path"] as? String) == "/api/v1/next" }
        check(next?["method"] as? String == "POST", "Sonraki → POST /api/v1/next")
        check((next?["auth"] as? String)?.hasPrefix("Bearer eyJ") == true, "istekte Bearer anahtarı var")
        check(log.allSatisfy { !(($0["headers"] as? [String]) ?? []).contains { $0.lowercased() == "cookie" } }, "çerez gönderilmiyor")

        _ = await server("POST", "/_mode/none")
        await waitUntil(4) { if case .snapshot(let s) = yt.read() { return s.title == nil } else { return false } }
        if case .snapshot(let s) = yt.read() {
            check(s.title == nil && !s.hasTrack, "204 → çalan şarkı yok")
        }

        print("Kötü niyetli anahtar")
        UserDefaults.standard.set("abc\r\nX-Evil: 1", forKey: "youtubeMusicToken")
        await waitUntil(4) { yt.connection == .needsAuthorization }
        check(yt.connection == .needsAuthorization, "geçersiz biçimli anahtar kullanılmaz → izin gerekiyor")
        let log2 = (await server("GET", "/_log") as? [[String: Any]]) ?? []
        check(log2.allSatisfy { !(($0["headers"] as? [String]) ?? []).contains("X-Evil") }, "başlık enjeksiyonu yok")

        yt.disconnect()
        check(UserDefaults.standard.string(forKey: "youtubeMusicToken") == nil, "Bağlantıyı kes → anahtar silindi")
        yt.setPolling(false)
        check(yt.connection == .idle, "yoklama durdu")

        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)
        print(failures == 0 ? "\nTÜM TESTLER GEÇTİ" : "\n\(failures) TEST BAŞARISIZ")
        exit(failures == 0 ? 0 : 1)
    }
}
