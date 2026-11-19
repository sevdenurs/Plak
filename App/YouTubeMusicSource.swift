import AppKit

/// YouTube Music'in resmi Mac uygulaması yok. Bu kaynak, açık kaynak "YouTube Music" masaüstü
/// uygulamasının (https://github.com/th-ch/youtube-music) "API Server" eklentisiyle konuşur.
///
/// Güvenlik notları:
/// - Sadece 127.0.0.1'e bağlanır (adres sabit, ayarlanamaz) ve proxy kullanmaz; erişim anahtarı bilgisayardan çıkmaz.
/// - YouTube Music uygulaması açık değilse hiç istek atılmaz (portu başka bir süreç dinliyor olabilir).
/// - Erişim anahtarı (JWT) sadece kullanıcı menüden "Bağlan"a basınca istenir ve YouTube Music'te
///   kullanıcı onayı gerekir. Anahtar, widget'ın okuyamadığı uygulama tercihlerinde saklanır.
/// - Cevaplar boyut sınırıyla okunur, kapak adresleri izinli alan adlarıyla sınırlıdır.
@MainActor
final class YouTubeMusicSource: ObservableObject, MusicSource {
    enum Connection: Equatable {
        /// Uygulama kapalı ya da bu kaynak kullanılmıyor
        case idle
        case connected
        /// Uygulama açık ama API Server eklentisi kapalı / farklı portta
        case serverUnavailable
        case needsAuthorization
        case authorizing
        case denied
    }

    let kind = PlayerSource.youtubeMusic
    let automationDenied = false
    static let artworkHosts = ["googleusercontent.com", "ytimg.com", "ggpht.com"]

    @Published private(set) var connection: Connection = .idle

    /// Durum anlamlı biçimde değişince çağrılır (koordinatör ekranı yeniler).
    var onChange: (() -> Void)?

    private static let clientID = "plak"
    private static let tokenKey = "youtubeMusicToken"
    private static let portKey = "youtubeMusicPort"
    private static let defaultPort = 26538
    private static let maxResponseBytes = 1024 * 1024

    private var snapshot: PlayerSnapshot?
    private var snapshotAt = Date()
    private var pollTask: Task<Void, Never>?
    private let appRunning: () -> Bool

    /// `appRunning` sadece testler için değiştirilir; normalde uygulamanın açık olup olmadığına bakar.
    init(appRunning: (() -> Bool)? = nil) {
        self.appRunning = appRunning ?? {
            NSRunningApplication.runningApplications(withBundleIdentifier: PlayerSource.youtubeMusic.bundleID)
                .contains { !$0.isTerminated }
        }
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.connectionProxyDictionary = [:] // yerel trafik asla bir proxy'ye gitmesin
        config.timeoutIntervalForRequest = 120  // izin penceresi için; yoklamalar istek başına daha kısa
        config.timeoutIntervalForResource = 130
        return URLSession(configuration: config)
    }()

    private var port: Int {
        let value = UserDefaults.standard.integer(forKey: Self.portKey)
        return (1024...65535).contains(value) ? value : Self.defaultPort
    }

    private var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    private var token: String? {
        get { UserDefaults.standard.string(forKey: Self.tokenKey).flatMap { Self.isPlausibleJWT($0) ? $0 : nil } }
        set { UserDefaults.standard.set(newValue, forKey: Self.tokenKey) }
    }

    // MARK: MusicSource

    func read() -> ReadResult {
        guard appRunning() else { return .notRunning }
        guard var s = snapshot else { return .snapshot(PlayerSnapshot()) } // bağlı değil → "çalmıyor"
        if s.player == .playing {
            s.position = min(s.position + Date().timeIntervalSince(snapshotAt), s.duration)
        }
        return .snapshot(s)
    }

    func perform(_ command: Shared.Command) {
        switch command {
        case .playPause: post("api/v1/toggle-play")
        case .next: post("api/v1/next")
        case .previous: post("api/v1/previous")
        }
    }

    func play() { post("api/v1/play") }

    func artworkData(for key: String) async -> Data? {
        await ArtworkStore.download(key, allowedHosts: Self.artworkHosts)
    }

    // MARK: Yoklama

    /// Koordinatör, bu kaynak kullanılacaksa ve uygulama açıksa yoklamayı başlatır.
    func setPolling(_ enabled: Bool) {
        if enabled {
            guard pollTask == nil else { return }
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let delay = await self?.poll() else { return }
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
        } else {
            pollTask?.cancel()
            pollTask = nil
            update(nil, connection: .idle)
        }
    }

    /// Bir sonraki yoklamaya kadar beklenecek süreyi döndürür.
    private func poll() async -> Double {
        guard appRunning() else {
            update(nil, connection: .idle)
            return 3
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/v1/song"), timeoutInterval: 3)
        authorize(&request)

        guard let (data, http) = await send(request) else {
            update(nil, connection: connection == .authorizing ? .authorizing : .serverUnavailable)
            return 5
        }
        switch http.statusCode {
        case 200:
            guard let info = try? JSONDecoder().decode(SongInfo.self, from: data) else {
                update(PlayerSnapshot(), connection: .connected)
                return 2
            }
            update(info.snapshot, connection: .connected)
            return 1.5
        case 204: // çalan bir şey yok
            update(PlayerSnapshot(), connection: .connected)
            return 2
        case 401, 403:
            if connection != .authorizing && connection != .denied { token = nil }
            update(nil, connection: connection == .authorizing || connection == .denied ? connection : .needsAuthorization)
            return 5
        default:
            update(nil, connection: .serverUnavailable)
            return 5
        }
    }

    private func update(_ new: PlayerSnapshot?, connection newConnection: Connection) {
        if connection != newConnection { connection = newConnection }
        let old = snapshot.map { s -> PlayerSnapshot in
            var s = s
            if s.player == .playing { s.position += Date().timeIntervalSince(snapshotAt) }
            return s
        }
        snapshot = new
        snapshotAt = Date()
        if Self.isSignificant(from: old, to: new) { onChange?() }
    }

    private static func isSignificant(from old: PlayerSnapshot?, to new: PlayerSnapshot?) -> Bool {
        guard let old, let new else { return (old == nil) != (new == nil) }
        if old.player != new.player || old.trackID != new.trackID || old.title != new.title
            || old.artist != new.artist || old.album != new.album || old.artworkKey != new.artworkKey
            || abs(old.duration - new.duration) > 0.5 {
            return true
        }
        return abs(old.position - new.position) > 2.5 // ileri/geri sarma
    }

    // MARK: Yetkilendirme

    /// YouTube Music'te "izin ver" penceresi açar; kullanıcı onaylarsa erişim anahtarı gelir.
    func connect() {
        guard appRunning(), connection != .authorizing else { return }
        connection = .authorizing
        Task {
            var request = URLRequest(url: baseURL.appendingPathComponent("auth/\(Self.clientID)"), timeoutInterval: 120)
            request.httpMethod = "POST"
            guard let (data, http) = await send(request) else {
                connection = .serverUnavailable
                return
            }
            switch http.statusCode {
            case 200:
                struct Auth: Decodable { let accessToken: String }
                if let auth = try? JSONDecoder().decode(Auth.self, from: data), Self.isPlausibleJWT(auth.accessToken) {
                    token = auth.accessToken
                    connection = .connected
                } else {
                    connection = .serverUnavailable
                }
            case 403:
                connection = .denied
            default:
                connection = .serverUnavailable
            }
            _ = await poll()
        }
    }

    func disconnect() {
        token = nil
        update(nil, connection: appRunning() ? .needsAuthorization : .idle)
    }

    private func authorize(_ request: inout URLRequest) {
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    }

    /// JWT biçimi: üç base64url parça. Başlığa (header) kontrolsüz veri yazılmasın diye doğrulanır.
    private static func isPlausibleJWT(_ s: String) -> Bool {
        guard s.count <= 4096 else { return false }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }

    // MARK: HTTP

    private func post(_ path: String) {
        guard appRunning() else { return }
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: 3)
        request.httpMethod = "POST"
        authorize(&request)
        Task {
            _ = await send(request)
            for ms in [300, 1000] {
                try? await Task.sleep(for: .milliseconds(ms))
                _ = await poll()
            }
        }
    }

    private func send(_ request: URLRequest) async -> (Data, HTTPURLResponse)? {
        // Adres her zaman yerel olmalı (ek güvence)
        guard request.url?.host == "127.0.0.1", request.url?.scheme == "http" else { return nil }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, data.count <= Self.maxResponseBytes
        else { return nil }
        return (data, http)
    }

    /// th-ch/youtube-music `GET /api/v1/song` cevabı (sadece kullandığımız alanlar)
    private struct SongInfo: Decodable {
        let title: String
        let artist: String
        let album: String?
        let imageSrc: String?
        let isPaused: Bool?
        let songDuration: Double
        let elapsedSeconds: Double?
        let videoId: String

        var snapshot: PlayerSnapshot {
            PlayerSnapshot(
                player: isPaused == false ? .playing : .paused,
                trackID: videoId,
                title: AppleScriptSource.nonEmpty(title),
                artist: AppleScriptSource.nonEmpty(artist),
                album: AppleScriptSource.nonEmpty(album),
                duration: max(0, songDuration),
                position: max(0, min(elapsedSeconds ?? 0, songDuration)),
                artworkKey: AppleScriptSource.nonEmpty(imageSrc)
            )
        }
    }
}
