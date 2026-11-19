import AppKit

/// Bir müzik uygulamasından okunan anlık durum.
struct PlayerSnapshot: Equatable {
    /// .playing, .paused ya da .stopped
    var player: NowPlayingState.Player = .stopped
    var trackID: String?
    var title: String?
    var artist: String?
    var album: String?
    var duration: TimeInterval = 0
    var position: TimeInterval = 0
    /// Kapağın kimliği (adres ya da şarkı kimliği). Değişince yeni kapak istenir.
    var artworkKey: String?

    var hasTrack: Bool { (player == .playing || player == .paused) && title != nil }
}

enum ReadResult {
    case notRunning
    /// Uygulama açık ama okunamadı (izin yok, geçici hata…)
    case failed
    case snapshot(PlayerSnapshot)
}

@MainActor
protocol MusicSource: AnyObject {
    var kind: PlayerSource { get }
    var automationDenied: Bool { get }
    func read() -> ReadResult
    func perform(_ command: Shared.Command)
    func play()
    /// Kapak için ham resim verisi. Doğrulama ve küçültme `ArtworkStore`'da yapılır.
    func artworkData(for key: String) async -> Data?
}

extension MusicSource {
    var isRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: kind.bundleID).contains { !$0.isTerminated }
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleID) }
    var isInstalled: Bool { appURL != nil }

    func open(activate: Bool, completion: (@MainActor () -> Void)? = nil) {
        guard let url = appURL else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activate
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            Task { @MainActor in completion?() }
        }
    }
}

// MARK: - AppleScript ortak

/// AppleScript ile konuşan kaynaklar için ortak kod.
/// Betik metinleri sabittir; dışarıdan gelen hiçbir veri betiğe eklenmez (AppleScript enjeksiyonu olmasın).
@MainActor
class AppleScriptSource {
    let kind: PlayerSource
    private(set) var automationDenied = false
    private var compiled: [String: NSAppleScript] = [:]

    init(kind: PlayerSource) { self.kind = kind }

    /// Not: Çağırmadan önce uygulamanın açık olduğu kontrol edilmeli, yoksa AppleScript uygulamayı başlatır.
    func execute(_ source: String) -> NSAppleEventDescriptor? {
        let script: NSAppleScript
        if let cached = compiled[source] {
            script = cached
        } else {
            guard let fresh = NSAppleScript(source: source) else { return nil }
            var error: NSDictionary?
            guard fresh.compileAndReturnError(&error) else {
                NSLog("Plak: \(kind.displayName) betiği derlenemedi: \(error ?? [:])")
                return nil
            }
            compiled[source] = fresh
            script = fresh
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            // -1743: Otomasyon izni verilmemiş, -1744: kullanıcıya sorulması gerekiyor
            if code == -1743 || code == -1744 { automationDenied = true }
            NSLog("Plak: \(kind.displayName) AppleScript hatası \(code)")
            return nil
        }
        automationDenied = false
        return result
    }

    /// "tell application id ... to <fiil>" — fiil her zaman koddaki sabitlerden gelir.
    func send(_ verb: StaticString) {
        _ = execute("tell application id \"\(kind.bundleID)\" to \(verb)")
    }

    nonisolated static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    nonisolated static func playerState(_ value: String?) -> NowPlayingState.Player {
        switch value {
        case "playing", "fast forwarding", "rewinding": return .playing
        case "paused": return .paused
        default: return .stopped
        }
    }
}

// MARK: - Spotify

@MainActor
final class SpotifySource: AppleScriptSource, MusicSource {
    /// Spotify kapak adresleri bu alan adlarından gelir
    static let artworkHosts = ["scdn.co", "spotifycdn.com"]

    init() { super.init(kind: .spotify) }

    private static let query = """
    tell application id "com.spotify.client"
        set ps to (player state as string)
        if ps is "stopped" then return {ps}
        set t to current track
        set tid to ""
        set tname to ""
        set tartist to ""
        set talbum to ""
        set tdur to 0
        set tpos to 0
        set tart to ""
        try
            set tid to id of t
        end try
        try
            set tname to name of t
        end try
        try
            set tartist to artist of t
        end try
        try
            set talbum to album of t
        end try
        try
            set tdur to duration of t
        end try
        try
            set tpos to player position
        end try
        try
            set tart to artwork url of t
        end try
        return {ps, tid, tname, tartist, talbum, tdur, tpos, tart}
    end tell
    """

    func read() -> ReadResult {
        guard isRunning else { return .notRunning }
        guard let r = execute(Self.query) else { return .failed }

        var s = PlayerSnapshot(player: Self.playerState(r.atIndex(1)?.stringValue))
        guard s.player != .stopped, r.numberOfItems >= 8 else { return .snapshot(s) }

        s.trackID = r.atIndex(2)?.stringValue
        s.title = Self.nonEmpty(r.atIndex(3)?.stringValue)
        s.artist = Self.nonEmpty(r.atIndex(4)?.stringValue)
        s.album = Self.nonEmpty(r.atIndex(5)?.stringValue)
        s.duration = max(0, (r.atIndex(6)?.doubleValue ?? 0) / 1000) // Spotify milisaniye verir
        s.position = max(0, r.atIndex(7)?.doubleValue ?? 0)
        s.artworkKey = Self.nonEmpty(r.atIndex(8)?.stringValue)
        return .snapshot(s)
    }

    func perform(_ command: Shared.Command) {
        switch command {
        case .playPause: send("playpause")
        case .next: send("next track")
        case .previous: send("previous track")
        }
    }

    func play() { send("play") }

    func artworkData(for key: String) async -> Data? {
        await ArtworkStore.download(key, allowedHosts: Self.artworkHosts)
    }
}

// MARK: - Apple Music

@MainActor
final class AppleMusicSource: AppleScriptSource, MusicSource {
    init() { super.init(kind: .appleMusic) }

    private static let query = """
    tell application id "com.apple.Music"
        set ps to (player state as string)
        if ps is "stopped" then return {ps}
        try
            set t to current track
        on error
            return {ps}
        end try
        set tid to ""
        set tname to ""
        set tartist to ""
        set talbum to ""
        set tdur to 0
        set tpos to 0
        set tstream to ""
        try
            set tid to persistent ID of t
        end try
        try
            set tname to name of t
        end try
        try
            set tartist to artist of t
        end try
        try
            set talbum to album of t
        end try
        try
            set tdur to duration of t
        end try
        try
            set tpos to player position
        end try
        try
            set tstream to current stream title
        end try
        return {ps, tid, tname, tartist, talbum, tdur, tpos, tstream}
    end tell
    """

    // Kapak ağdan değil, doğrudan Music uygulamasından ham veri olarak gelir.
    private static let artworkQuery = """
    tell application id "com.apple.Music"
        try
            set t to current track
            if (count of artworks of t) > 0 then return raw data of artwork 1 of t
        end try
        return ""
    end tell
    """

    func read() -> ReadResult {
        guard isRunning else { return .notRunning }
        guard let r = execute(Self.query) else { return .failed }

        var s = PlayerSnapshot(player: Self.playerState(r.atIndex(1)?.stringValue))
        guard s.player != .stopped, r.numberOfItems >= 8 else { return .snapshot(s) }

        let id = Self.nonEmpty(r.atIndex(2)?.stringValue)
        let name = Self.nonEmpty(r.atIndex(3)?.stringValue)
        let stream = Self.nonEmpty(r.atIndex(8)?.stringValue)
        s.trackID = id
        if let stream {
            // Radyo: istasyon adı alt satıra, yayındaki şarkı başlığa
            s.title = stream
            s.artist = name
        } else {
            s.title = name
            s.artist = Self.nonEmpty(r.atIndex(4)?.stringValue)
            s.album = Self.nonEmpty(r.atIndex(5)?.stringValue)
        }
        s.duration = max(0, r.atIndex(6)?.doubleValue ?? 0) // saniye
        s.position = max(0, r.atIndex(7)?.doubleValue ?? 0)
        if let key = id ?? name.map({ [$0, s.artist ?? "", s.album ?? ""].joined(separator: "|") }) {
            s.artworkKey = key
        }
        return .snapshot(s)
    }

    func perform(_ command: Shared.Command) {
        switch command {
        case .playPause: send("playpause")
        case .next: send("next track")
        case .previous: send("previous track")
        }
    }

    func play() { send("play") }

    func artworkData(for key: String) async -> Data? {
        guard isRunning, let r = execute(Self.artworkQuery) else { return nil }
        let data = r.data
        return data.count > 16 ? data : nil
    }
}
