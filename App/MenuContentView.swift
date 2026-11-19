import SwiftUI

/// Menü çubuğu simgesine tıklayınca açılan küçük panel.
struct MenuContentView: View {
    @ObservedObject var bridge: PlayerBridge
    @ObservedObject var youtube: YouTubeMusicSource
    @State private var launchAtLogin = LoginItem.isEnabled

    private var showsYouTubeSection: Bool {
        (bridge.preferredSource == nil || bridge.preferredSource == .youtubeMusic)
            && (youtube.isInstalled || bridge.preferredSource == .youtubeMusic)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NowPlayingCard(bridge: bridge)

            ForEach(bridge.deniedSources) { source in
                AutomationWarning(source: source)
            }

            Divider()

            Picker("Kaynak", selection: $bridge.preferredSource) {
                Text("Otomatik (çalan uygulama)").tag(PlayerSource?.none)
                Divider()
                ForEach(PlayerSource.allCases) { source in
                    Text(source.displayName).tag(PlayerSource?.some(source))
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)

            if showsYouTubeSection {
                YouTubeMusicSection(youtube: youtube)
            }

            Divider()

            Toggle("Oturum açılışında başlat", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
                .onChange(of: launchAtLogin) { _, enabled in LoginItem.set(enabled) }

            Text("Widget'ı eklemek için masaüstüne sağ tıkla → **Widget'ları Düzenle…** → **Plak**.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Çık") { NSApp.terminate(nil) }
                    .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }
}

private struct AutomationWarning: View {
    let source: PlayerSource

    /// Sistem Ayarları'ndaki adıyla, belirtme ekiyle
    private var settingsName: String {
        switch source {
        case .spotify: return "Spotify'ı"
        case .appleMusic: return "Müzik'i"
        case .youtubeMusic: return "YouTube Music'i"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("\(source.displayName) kontrol izni yok", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.orange)
            Text("Sistem Ayarları → Gizlilik ve Güvenlik → Otomasyon → Plak altında \(settingsName) aç.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Ayarları Aç") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.small)
        }
    }
}

private struct YouTubeMusicSection: View {
    @ObservedObject var youtube: YouTubeMusicSource

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text("YouTube Music: \(statusText)")
                    .font(.caption.weight(.medium))
                Spacer(minLength: 0)
                if youtube.connection == .authorizing {
                    ProgressView().controlSize(.mini)
                }
            }
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch youtube.connection {
            case .needsAuthorization, .denied:
                Button(youtube.connection == .denied ? "Tekrar dene" : "Bağlan") { youtube.connect() }
                    .controlSize(.small)
            case .connected:
                Button("Bağlantıyı kes") { youtube.disconnect() }
                    .controlSize(.small)
            default:
                EmptyView()
            }
        }
    }

    private var statusText: String {
        switch youtube.connection {
        case .idle: return "uygulama kapalı"
        case .connected: return "bağlı"
        case .serverUnavailable: return "API sunucusu kapalı"
        case .needsAuthorization: return "izin gerekiyor"
        case .authorizing: return "izin bekleniyor…"
        case .denied: return "izin verilmedi"
        }
    }

    private var statusColor: Color {
        switch youtube.connection {
        case .connected: return .green
        case .idle: return .secondary
        case .authorizing: return .yellow
        default: return .orange
        }
    }

    private var hint: String? {
        switch youtube.connection {
        case .serverUnavailable:
            return "YouTube Music uygulamasında Eklentiler (Plugins) → API Server'ı aç. Ayrıntılar README'de."
        case .needsAuthorization:
            return "Bağlan'a basınca YouTube Music'te bir izin penceresi açılır."
        case .authorizing:
            return "YouTube Music'te açılan pencerede izin ver."
        default:
            return nil
        }
    }
}

private struct NowPlayingCard: View {
    @ObservedObject var bridge: PlayerBridge

    private var state: NowPlayingState { bridge.state }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                artwork
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onTapGesture { bridge.openActivePlayer() }

                VStack(alignment: .leading, spacing: 3) {
                    if let source = state.source, state.player != .notRunning {
                        Text(source.displayName.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Text(state.displayTitle).font(.headline).lineLimit(1)
                    Text(state.displaySubtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 22) {
                        Button { bridge.perform(.previous) } label: { Image(systemName: "backward.fill") }
                            .disabled(!state.hasTrack)
                        Button { bridge.perform(.playPause) } label: {
                            Image(systemName: state.player == .playing ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .frame(width: 24)
                        }
                        Button { bridge.perform(.next) } label: { Image(systemName: "forward.fill") }
                            .disabled(!state.hasTrack)
                    }
                    .buttonStyle(.plain)
                    .font(.title3)
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }

            if state.hasTrack {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let pos = state.position(at: context.date)
                    VStack(spacing: 3) {
                        ProgressView(value: state.duration > 0 ? pos / state.duration : 0)
                        HStack {
                            Text(formatClock(pos))
                            Spacer()
                            Text("−" + formatClock(state.duration - pos))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var artwork: some View {
        if let image = bridge.artwork {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.secondary.opacity(0.2)
                Image(systemName: "music.note").font(.title).foregroundStyle(.secondary)
            }
        }
    }
}
