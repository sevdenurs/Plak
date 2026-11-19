import AppIntents
import Foundation

// Widget düğmeleri yardımcı uygulamaya Darwin bildirimi gönderir; Spotify'ı o kontrol eder.
// Ardından durum dosyası güncellenene kadar kısa bir süre bekleriz ki widget yeni hâliyle yenilensin.

struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Çal / Duraklat"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await sendAndWait(.playPause)
        return .result()
    }
}

struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Sonraki Şarkı"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await sendAndWait(.next)
        return .result()
    }
}

struct PreviousTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Önceki Şarkı"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await sendAndWait(.previous)
        return .result()
    }
}

private func sendAndWait(_ command: Shared.Command) async {
    let before = stateModificationDate()
    Shared.post(command)
    for _ in 0..<16 { // en fazla ~1.2 sn
        try? await Task.sleep(nanoseconds: 75_000_000)
        if stateModificationDate() != before {
            try? await Task.sleep(nanoseconds: 60_000_000)
            return
        }
    }
}

private func stateModificationDate() -> Date? {
    let attrs = try? FileManager.default.attributesOfItem(atPath: Shared.stateURL.path)
    return attrs?[.modificationDate] as? Date
}
