import SwiftUI
import ServiceManagement

@main
struct PlakApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var bridge = PlayerBridge.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(bridge: bridge, youtube: bridge.youtube)
        } label: {
            Image(systemName: "music.note")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = PlayerBridge.shared
        LoginItem.syncOnLaunch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        PlayerBridge.shared.helperWillQuit()
    }

    /// Widget'a tıklanınca gelen adresler. Herhangi bir web sayfası ya da uygulama bu adresleri açabilir,
    /// bu yüzden sadece zararsız iki komut tanınır, geri kalanı yok sayılır:
    ///   plak://player → çalan müzik uygulamasını öne getir ("spotify" eski adı)
    ///   plak://open   → sadece yardımcı uygulamayı başlat
    @MainActor
    func application(_ application: NSApplication, open urls: [URL]) {
        let hosts = urls.filter { $0.scheme?.lowercased() == "plak" }.compactMap { $0.host?.lowercased() }
        if hosts.contains(where: { $0 == "player" || $0 == "spotify" }) {
            PlayerBridge.shared.openActivePlayer()
        }
    }
}

enum LoginItem {
    private static let preferenceKey = "launchAtLogin"

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Menüdeki anahtar
    static func set(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: preferenceKey)
        apply(enabled)
    }

    /// Her açılışta tercihi uygula (varsayılan: açık). Uygulama taşınmışsa kaydı yeni yere günceller.
    static func syncOnLaunch() {
        let wanted = UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true
        if wanted { apply(true) }
    }

    private static func apply(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Plak: giriş öğesi ayarlanamadı: \(error)")
        }
    }
}
