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

            Picker("Source", selection: $bridge.preferredSource) {
                Text("Automatic (whichever is playing)").tag(PlayerSource?.none)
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

            Toggle("Launch at login", isOn: $launchAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
                .onChange(of: launchAtLogin) { _, enabled in LoginItem.set(enabled) }

            Text("To add the widget, right-click the desktop → **Edit Widgets…** → **Plak**.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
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

    /// Sistem Ayarları'nda ne açılacağı. Uygulama adı Türkçede ek aldığı için (Spotify'ı, Müzik'i)
    /// her kaynak ayrı bir cümle olarak çevrilir.
    private var instructions: String {
        switch source {
        case .spotify:
            return String(localized: "Go to System Settings → Privacy & Security → Automation → Plak and turn on Spotify.")
        case .appleMusic:
            return String(localized: "Go to System Settings → Privacy & Security → Automation → Plak and turn on Music.")
        case .youtubeMusic:
            return String(localized: "Go to System Settings → Privacy & Security → Automation → Plak and turn on YouTube Music.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("No permission to control \(source.displayName)", systemImage: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.orange)
            Text(instructions)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") {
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
            case .needsAuthorization:
                Button("Connect") { youtube.connect() }
                    .controlSize(.small)
            case .denied:
                Button("Try Again") { youtube.connect() }
                    .controlSize(.small)
            case .connected:
                Button("Disconnect") { youtube.disconnect() }
                    .controlSize(.small)
            default:
                EmptyView()
            }
        }
    }

    private var statusText: String {
        switch youtube.connection {
        case .idle: return String(localized: "app closed", comment: "YouTube Music connection status")
        case .connected: return String(localized: "connected", comment: "YouTube Music connection status")
        case .serverUnavailable: return String(localized: "API server off", comment: "YouTube Music connection status")
        case .needsAuthorization: return String(localized: "permission needed", comment: "YouTube Music connection status")
        case .authorizing: return String(localized: "waiting for permission…", comment: "YouTube Music connection status")
        case .denied: return String(localized: "permission denied", comment: "YouTube Music connection status")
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
            return String(localized: "In the YouTube Music app, turn on Plugins → API Server. See the README for details.")
        case .needsAuthorization:
            return String(localized: "Clicking Connect opens a permission prompt in YouTube Music.")
        case .authorizing:
            return String(localized: "Click Allow in the prompt that opened in YouTube Music.")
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
