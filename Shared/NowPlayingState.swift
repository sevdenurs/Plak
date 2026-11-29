import Foundation

/// Desteklenen müzik uygulamaları.
enum PlayerSource: String, Codable, CaseIterable, Identifiable {
    case spotify, appleMusic, youtubeMusic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .youtubeMusic: return "YouTube Music"
        }
    }

    /// "Bir şarkı aç" ipucu. Türkçede uygulama adına gelen ek (Spotify'da / Apple Music'te) değiştiği için
    /// her kaynak ayrı bir cümle olarak çevrilir.
    var playSomethingPrompt: String {
        switch self {
        case .spotify: return String(localized: "Play a song in Spotify")
        case .appleMusic: return String(localized: "Play a song in Apple Music")
        case .youtubeMusic: return String(localized: "Play a song in YouTube Music")
        }
    }

    var bundleID: String {
        switch self {
        case .spotify: return "com.spotify.client"
        case .appleMusic: return "com.apple.Music"
        // https://github.com/th-ch/youtube-music (YouTube Music için açık kaynak masaüstü uygulaması)
        case .youtubeMusic: return "com.github.th-ch.youtube-music"
        }
    }
}

/// Yardımcı uygulamanın yazdığı, widget'ın okuduğu "şu an çalan" bilgisi.
struct NowPlayingState: Codable, Equatable {
    enum Player: String, Codable {
        case playing, paused, stopped, notRunning
    }

    var player: Player = .notRunning
    /// Bilgi hangi uygulamadan geldi (eski sürümlerin dosyasında yok, o yüzden isteğe bağlı)
    var source: PlayerSource?
    var trackID: String?
    var title: String?
    var artist: String?
    var album: String?
    /// Saniye
    var duration: TimeInterval = 0
    /// `capturedAt` anındaki konum (saniye)
    var position: TimeInterval = 0
    var capturedAt: Date = Date()
    /// `Shared.directory` içindeki kapak dosyasının adı
    var artworkFile: String?
    var helperPID: Int32 = 0
    var helperRunning: Bool = false

    var hasTrack: Bool {
        (player == .playing || player == .paused) && title != nil
    }

    func position(at date: Date) -> TimeInterval {
        guard player == .playing else { return min(position, duration) }
        return min(position + date.timeIntervalSince(capturedAt), duration)
    }

    /// Çalmaya devam ederse şarkının başladığı ve biteceği anlar (widget'taki canlı sayaçlar için).
    func playbackInterval(now: Date) -> ClosedRange<Date>? {
        guard duration > 0 else { return nil }
        let start = now.addingTimeInterval(-position(at: now))
        return start...start.addingTimeInterval(duration)
    }

    // MARK: Ekranda görünen metinler (menü ve widget ortak)
    // Çeviriler Shared/Localizable.xcstrings'te. Metinler gösterilirken çevrilir; böylece uygulama ve widget
    // kendi dillerinde gösterir, durum dosyasına dil bilgisi girmez.

    var displayTitle: String {
        switch player {
        case .notRunning:
            let name = source?.displayName ?? String(localized: "Music app")
            return String(localized: "\(name) is closed")
        case .stopped: return String(localized: "Nothing is playing")
        default: return title ?? String(localized: "Unknown song")
        }
    }

    var displaySubtitle: String {
        switch player {
        case .notRunning: return String(localized: "Press ▶︎ to start")
        case .stopped: return source?.playSomethingPrompt ?? String(localized: "Play a song")
        default: return [artist, album].compactMap { $0 }.joined(separator: " – ")
        }
    }
}

enum Shared {
    static let widgetKind = "PlakWidget"

    /// ~/Library/Application Support/Plak — widget sandbox içinde olsa da gerçek ev dizinini kullanır.
    static var directory: URL {
        URL(fileURLWithPath: realHomeDirectory, isDirectory: true)
            .appendingPathComponent("Library/Application Support/Plak", isDirectory: true)
    }

    static var stateURL: URL { directory.appendingPathComponent("state.json") }

    /// Widget'ın okuyacağı kapak dosyası için üst sınır (widget'ın bellek sınırı düşük)
    static let maxArtworkFileBytes = 5 * 1024 * 1024
    private static let maxStateFileBytes = 64 * 1024

    private static var realHomeDirectory: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }

    /// Klasörü sadece kullanıcının okuyabileceği izinlerle (0700) oluşturur.
    static func ensureDirectory() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    static func loadState() -> NowPlayingState? {
        guard fileSize(stateURL).map({ $0 <= maxStateFileBytes }) == true,
              let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(NowPlayingState.self, from: data)
    }

    static func saveState(_ state: NowPlayingState) throws {
        try ensureDirectory()
        let data = try JSONEncoder().encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    /// Kapak dosyasının yolu. Dosya adı durum dosyasından geldiği için doğrulanır:
    /// yalnızca yardımcı uygulamanın ürettiği "artwork-XXXXXXXX.jpg" biçimi kabul edilir (klasör dışına çıkılamaz).
    static func artworkURL(for state: NowPlayingState) -> URL? {
        guard let name = state.artworkFile, isValidArtworkName(name) else { return nil }
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    static func isValidArtworkName(_ name: String) -> Bool {
        guard name.hasPrefix("artwork-"), name.hasSuffix(".jpg"), name.count <= 64 else { return false }
        let stem = name.dropFirst("artwork-".count).dropLast(".jpg".count)
        return !stem.isEmpty && stem.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    static func fileSize(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
    }

    // MARK: Widget → yardımcı uygulama komutları (Darwin bildirimleri)

    enum Command: String, CaseIterable {
        case playPause, next, previous

        var notificationName: String { "local.plak.command.\(rawValue)" }

        init?(notificationName: String) {
            guard let match = Self.allCases.first(where: { $0.notificationName == notificationName }) else {
                return nil
            }
            self = match
        }
    }

    static func post(_ command: Command) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(command.notificationName as CFString),
            nil, nil, true
        )
    }
}

/// 3:55 biçiminde süre
func formatClock(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    return String(format: "%d:%02d", total / 60, total % 60)
}
