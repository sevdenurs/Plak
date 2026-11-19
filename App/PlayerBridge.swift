import AppKit
import WidgetKit

/// Müzik uygulamalarını (Spotify, Apple Music, YouTube Music) okur/kontrol eder,
/// seçilen ya da o an çalan uygulamanın durumunu widget'ın okuyacağı dosyaya yazar.
@MainActor
final class PlayerBridge: ObservableObject {
    static let shared = PlayerBridge()

    @Published private(set) var state = NowPlayingState()
    @Published private(set) var artwork: NSImage?
    /// Otomasyon izni verilmemiş uygulamalar
    @Published private(set) var deniedSources: [PlayerSource] = []
    /// nil = otomatik (hangisi çalıyorsa)
    @Published var preferredSource: PlayerSource? {
        didSet {
            guard preferredSource != oldValue else { return }
            UserDefaults.standard.set(preferredSource?.rawValue, forKey: Self.preferenceKey)
            updateYouTubePolling()
            refresh(force: true)
        }
    }

    let spotify = SpotifySource()
    let appleMusic = AppleMusicSource()
    let youtube = YouTubeMusicSource()

    private static let preferenceKey = "preferredSource"
    private var sources: [MusicSource] { [spotify, appleMusic, youtube] }
    /// Son seçilen kaynak; birden fazla uygulama açıkken gereksiz yere atlamayalım
    private var activeSource: PlayerSource?

    private var lastWritten: NowPlayingState?
    private var artworkKey: String?
    private var artworkLoading = false
    private var artworkTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var lastRemoteCommand = Date.distantPast

    private init() {
        preferredSource = UserDefaults.standard.string(forKey: Self.preferenceKey).flatMap(PlayerSource.init(rawValue:))
        state.helperPID = ProcessInfo.processInfo.processIdentifier
        state.helperRunning = true
        try? Shared.ensureDirectory()
        youtube.onChange = { PlayerBridge.shared.refresh() }
        startObserving()
        updateYouTubePolling()
        refresh(force: true)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { _ in
            Task { @MainActor in PlayerBridge.shared.refresh() }
        }
    }

    private func source(_ kind: PlayerSource) -> MusicSource {
        switch kind {
        case .spotify: return spotify
        case .appleMusic: return appleMusic
        case .youtubeMusic: return youtube
        }
    }

    // MARK: Durum okuma

    func refresh(force: Bool = false) {
        var new = state
        new.capturedAt = Date()
        new.helperPID = ProcessInfo.processInfo.processIdentifier
        new.helperRunning = true

        let candidates = preferredSource.map { [source($0)] } ?? sources
        var results: [(source: MusicSource, snapshot: PlayerSnapshot)] = []
        var failed: Set<PlayerSource> = []
        for src in candidates {
            switch src.read() {
            case .notRunning: break
            case .failed: failed.insert(src.kind)
            case .snapshot(let s): results.append((src, s))
            }
        }
        let denied = sources.filter { $0.automationDenied }.map { $0.kind }
        if denied != deniedSources { deniedSources = denied }

        let chosen = Self.choose(from: results, sticky: activeSource)

        // Son kullanılan uygulama geçici olarak okunamadıysa ekranı boşa çıkarma (eski davranış)
        if let sticky = activeSource, failed.contains(sticky), chosen?.snapshot.player != .playing {
            return
        }

        guard let chosen else {
            new.player = .notRunning
            new.source = preferredSource ?? activeSource ?? (failed.first ?? defaultLaunchSource()?.kind)
            clearTrack(&new)
            commit(new, force: force)
            return
        }

        let (src, snap) = (chosen.source, chosen.snapshot)
        activeSource = src.kind
        new.source = src.kind
        new.player = snap.player
        guard snap.hasTrack else {
            clearTrack(&new)
            commit(new, force: force)
            return
        }
        new.trackID = snap.trackID
        new.title = snap.title
        new.artist = snap.artist
        new.album = snap.album
        new.duration = snap.duration
        new.position = snap.position

        let key = snap.artworkKey.map { "\(src.kind.rawValue)|\($0)" }
        if key != artworkKey {
            // Yeni kapak: inene kadar bekle, sonra tek seferde yaz (widget'ı gereksiz yenilemeyelim)
            artworkKey = key
            new.artworkFile = nil
            artwork = nil
            state = new
            loadArtwork(key: key, rawKey: snap.artworkKey, from: src)
            return
        }
        if artworkLoading {
            state = new // kapak gelince yazılacak
            return
        }
        commit(new, force: force)
    }

    /// Önce çalan, sonra duraklatılmış, sonra açık olan kaynak. Eşitlikte son kullanılan, sonra liste sırası.
    private static func choose(
        from results: [(source: MusicSource, snapshot: PlayerSnapshot)], sticky: PlayerSource?
    ) -> (source: MusicSource, snapshot: PlayerSnapshot)? {
        let tiers: [(PlayerSnapshot) -> Bool] = [
            { $0.player == .playing && $0.hasTrack },
            { $0.hasTrack },
            { _ in true },
        ]
        for tier in tiers {
            let matches = results.filter { tier($0.snapshot) }
            if let match = matches.first(where: { $0.source.kind == sticky }) ?? matches.first {
                return match
            }
        }
        return nil
    }

    private func clearTrack(_ s: inout NowPlayingState) {
        s.trackID = nil
        s.title = nil
        s.artist = nil
        s.album = nil
        s.duration = 0
        s.position = 0
        s.artworkFile = nil
        artworkTask?.cancel()
        artworkLoading = false
        artworkKey = nil
        artwork = nil
    }

    private func commit(_ new: NowPlayingState, force: Bool = false) {
        state = new
        guard force || Self.isSignificant(from: lastWritten, to: new) else { return }
        do {
            try Shared.saveState(new)
            lastWritten = new
        } catch {
            NSLog("Plak: durum yazılamadı: \(error.localizedDescription)")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: Shared.widgetKind)
    }

    /// Widget'ı sadece gerçekten bir şey değiştiyse yenile (şarkı, durum, kapak ya da ileri/geri sarma).
    private static func isSignificant(from old: NowPlayingState?, to new: NowPlayingState) -> Bool {
        guard let old else { return true }
        if old.player != new.player || old.source != new.source || old.trackID != new.trackID
            || old.title != new.title || old.artist != new.artist || old.album != new.album
            || old.artworkFile != new.artworkFile || old.helperRunning != new.helperRunning
            || abs(old.duration - new.duration) > 0.5 {
            return true
        }
        return abs(old.position(at: new.capturedAt) - new.position) > 2
    }

    // MARK: Kapak

    private func loadArtwork(key: String?, rawKey: String?, from src: MusicSource) {
        artworkTask?.cancel()
        guard let key, let rawKey else {
            artworkLoading = false
            commit(state)
            return
        }
        artworkLoading = true
        artworkTask = Task { [weak self] in
            var file: String?
            if let data = await src.artworkData(for: rawKey) {
                file = await Task.detached(priority: .utility) { ArtworkStore.saveThumbnail(data) }.value
            }
            guard !Task.isCancelled, let self, self.artworkKey == key else { return }
            self.artworkLoading = false
            var s = self.state
            s.artworkFile = file
            self.artwork = file.flatMap { NSImage(contentsOf: Shared.directory.appendingPathComponent($0)) }
            self.commit(s)
            ArtworkStore.removeOld(keeping: file)
        }
    }

    // MARK: Kontrol

    func perform(_ command: Shared.Command) {
        guard let kind = state.source, state.player != .notRunning, source(kind).isRunning else {
            if command == .playPause { launchAndPlay() }
            return
        }
        source(kind).perform(command)
        refresh()
        Task { @MainActor in
            for ms in [250, 900] {
                try? await Task.sleep(for: .milliseconds(ms))
                PlayerBridge.shared.refresh()
            }
        }
    }

    /// Widget'tan (Darwin bildirimi) gelen komutlar. Bildirimi bilgisayardaki herhangi bir süreç
    /// gönderebildiği için sadece çal/duraklat/ileri/geri yapılır ve saniyede ~8 komutla sınırlanır.
    fileprivate func handleRemoteCommand(_ command: Shared.Command) {
        let now = Date()
        guard now.timeIntervalSince(lastRemoteCommand) >= 0.12 else { return }
        lastRemoteCommand = now
        perform(command)
    }

    /// Hiçbir uygulama açık değilken ▶︎: tercih edilen / son kullanılan uygulamayı aç ve çalmayı dene
    private func launchAndPlay() {
        guard let src = defaultLaunchSource() else { return }
        src.open(activate: src.kind == .youtubeMusic) {
            guard src.kind != .youtubeMusic else { return } // YouTube Music'i açmak yeterli
            Task { @MainActor in
                let bridge = PlayerBridge.shared
                for attempt in 0..<6 {
                    try? await Task.sleep(for: .seconds(1.5))
                    bridge.refresh()
                    if bridge.state.player == .playing, bridge.state.source == src.kind { return }
                    if attempt >= 1 { src.play() }
                }
            }
        }
    }

    private func defaultLaunchSource() -> MusicSource? {
        let order = [preferredSource, state.source, activeSource].compactMap { $0 } + [.spotify, .appleMusic]
        for kind in order where source(kind).isInstalled { return source(kind) }
        return nil
    }

    /// Kapağa / widget'a tıklanınca çalan uygulamayı öne getir
    func openActivePlayer() {
        defaultLaunchSource()?.open(activate: true)
    }

    // MARK: Gözlemciler

    private func updateYouTubePolling() {
        let wanted = (preferredSource == nil || preferredSource == .youtubeMusic) && youtube.isRunning
        youtube.setPolling(wanted)
    }

    private func startObserving() {
        // Spotify ve Music her çal/duraklat/şarkı değişiminde bu bildirimleri yayınlar
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    PlayerBridge.shared.refresh()
                }
            })
        }

        let watched = Set(PlayerSource.allCases.map(\.bundleID))
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(wnc.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier, watched.contains(id) else { return }
                let launched = name == NSWorkspace.didLaunchApplicationNotification
                Task { @MainActor in
                    if launched { try? await Task.sleep(for: .seconds(2)) }
                    PlayerBridge.shared.updateYouTubePolling()
                    PlayerBridge.shared.refresh()
                }
            })
        }

        // Widget düğmeleri → Darwin bildirimi → burada ilgili uygulamaya komut
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        for command in Shared.Command.allCases {
            CFNotificationCenterAddObserver(center, observer, { _, _, name, _, _ in
                guard let cfName = name?.rawValue,
                      let command = Shared.Command(notificationName: cfName as String) else { return }
                Task { @MainActor in PlayerBridge.shared.handleRemoteCommand(command) }
            }, command.notificationName as CFString, nil, .deliverImmediately)
        }
    }

    func helperWillQuit() {
        var s = state
        s.helperRunning = false
        try? Shared.saveState(s)
        WidgetCenter.shared.reloadTimelines(ofKind: Shared.widgetKind)
    }
}
