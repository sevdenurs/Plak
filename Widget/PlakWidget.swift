import AppIntents
import SwiftUI
import WidgetKit

@main
struct PlakWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Shared.widgetKind, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("The song playing in Spotify, Apple Music or YouTube Music, with artwork and play/pause, next and previous.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

// MARK: - Zaman çizelgesi

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let state: NowPlayingState
    let artworkData: Data?
    let helperAlive: Bool

    static func current() -> NowPlayingEntry {
        let now = Date()
        guard let state = Shared.loadState() else {
            return NowPlayingEntry(date: now, state: NowPlayingState(), artworkData: nil, helperAlive: false)
        }
        // Widget'ın bellek sınırı düşük: beklenmedik büyüklükteki dosyaları okuma
        let data = Shared.artworkURL(for: state).flatMap { url -> Data? in
            guard let size = Shared.fileSize(url), size <= Shared.maxArtworkFileBytes else { return nil }
            return try? Data(contentsOf: url)
        }
        return NowPlayingEntry(date: now, state: state, artworkData: data, helperAlive: isHelperAlive(state))
    }

    static var sample: NowPlayingEntry {
        var s = NowPlayingState()
        s.player = .playing
        s.title = String(localized: "Song title", comment: "Widget gallery preview")
        s.artist = String(localized: "Artist", comment: "Widget gallery preview")
        s.album = String(localized: "Album", comment: "Widget gallery preview")
        s.duration = 297
        s.position = 235
        s.helperRunning = true
        return NowPlayingEntry(date: Date(), state: s, artworkData: nil, helperAlive: true)
    }

    private static func isHelperAlive(_ s: NowPlayingState) -> Bool {
        guard s.helperRunning, s.helperPID > 0 else { return false }
        if kill(s.helperPID, 0) == 0 { return true }
        return errno == EPERM // süreç var ama sinyal izni yok (sandbox)
    }
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        let entry = NowPlayingEntry.current()
        completion(context.isPreview && !entry.state.hasTrack ? .sample : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let entry = NowPlayingEntry.current()
        // Asıl yenilemeyi yardımcı uygulama tetikler; yedek olarak şarkı bitince kendimiz de yenileriz.
        let policy: TimelineReloadPolicy
        if entry.state.player == .playing, let range = entry.state.playbackInterval(now: entry.date) {
            policy = .after(range.upperBound.addingTimeInterval(1.5))
        } else {
            policy = .after(entry.date.addingTimeInterval(30 * 60))
        }
        completion(Timeline(entries: [entry], policy: policy))
    }
}

// MARK: - Görünüm

extension NowPlayingEntry {
    var artworkImage: NSImage? { artworkData.flatMap(NSImage.init(data:)) }
    var isPlaying: Bool { state.player == .playing }

    var titleText: String { state.displayTitle }
    var subtitleText: String { state.displaySubtitle }
}

struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            if !entry.helperAlive {
                HelperOfflineView()
            } else if family == .systemSmall {
                SmallLayout(entry: entry)
            } else {
                MediumLayout(entry: entry)
            }
        }
        .environment(\.colorScheme, .dark)
        .widgetURL(URL(string: entry.helperAlive ? "plak://player" : "plak://open"))
        .containerBackground(for: .widget) {
            WidgetBackground(artwork: entry.artworkImage)
        }
    }
}

private struct MediumLayout: View {
    let entry: NowPlayingEntry

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(image: entry.artworkImage, cornerRadius: 10)

            VStack(alignment: .leading, spacing: 0) {
                Text(entry.titleText)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(entry.subtitleText)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .padding(.top, 2)

                Spacer(minLength: 4)
                ControlsRow(entry: entry, scale: 1)
                Spacer(minLength: 4)

                PlaybackProgress(entry: entry, showsTimes: true)
            }
        }
        .padding(14)
    }
}

private struct SmallLayout: View {
    let entry: NowPlayingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArtworkView(image: entry.artworkImage, cornerRadius: 8)
                .frame(width: 54, height: 54)

            Spacer(minLength: 6)

            Text(entry.titleText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(entry.subtitleText)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .padding(.bottom, 6)

            PlaybackProgress(entry: entry, showsTimes: false)
                .padding(.bottom, 4)
            ControlsRow(entry: entry, scale: 0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
    }
}

private struct ControlsRow: View {
    let entry: NowPlayingEntry
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button(intent: PreviousTrackIntent()) {
                icon("backward.fill", size: 19)
            }
            .disabled(!entry.state.hasTrack)
            Spacer(minLength: 0)
            Button(intent: PlayPauseIntent()) {
                icon(entry.isPlaying ? "pause.fill" : "play.fill", size: 27)
            }
            Spacer(minLength: 0)
            Button(intent: NextTrackIntent()) {
                icon("forward.fill", size: 19)
            }
            .disabled(!entry.state.hasTrack)
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.85))
    }

    private func icon(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size * scale, weight: .regular))
            .frame(width: 40 * scale, height: 32 * scale)
            .contentShape(Rectangle())
    }
}

private struct PlaybackProgress: View {
    let entry: NowPlayingEntry
    let showsTimes: Bool

    private var state: NowPlayingState { entry.state }

    var body: some View {
        VStack(spacing: 4) {
            if entry.isPlaying, let range = state.playbackInterval(now: entry.date) {
                // Widget içinde canlı ilerleyen çubuk ve sayaçlar (sistem kendisi günceller)
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                if showsTimes {
                    HStack(spacing: 0) {
                        Text(timerInterval: range, countsDown: false)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("−\(Text(timerInterval: range, countsDown: true))")
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else {
                let pos = state.position(at: entry.date)
                ProgressView(value: state.duration > 0 ? pos / state.duration : 0)
                if showsTimes {
                    HStack {
                        Text(state.hasTrack ? formatClock(pos) : "–:––")
                        Spacer()
                        Text(state.hasTrack ? "−" + formatClock(state.duration - pos) : "–:––")
                    }
                }
            }
        }
        .progressViewStyle(.linear)
        .tint(Color(red: 0.24, green: 0.52, blue: 1.0))
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.55))
    }
}

private struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .fullColorInWidgets()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.28), Color(white: 0.18)],
                                       startPoint: .top, endPoint: .bottom)
                        Image(systemName: "music.note")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
    }
}

private struct WidgetBackground: View {
    let artwork: NSImage?

    var body: some View {
        ZStack {
            Color(red: 0.11, green: 0.11, blue: 0.12)
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 40)
                    .opacity(0.45)
                Color.black.opacity(0.25)
            }
        }
    }
}

private struct HelperOfflineView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note.list")
                .font(.system(size: 26))
            Text("Plak is closed")
                .font(.system(size: 13, weight: .semibold))
            Text("Click to open")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension Image {
    @ViewBuilder func fullColorInWidgets() -> some View {
        if #available(macOS 15.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}
