import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Kapak resimlerini indirir, doğrular, küçültür ve widget'ın okuyacağı klasöre JPEG olarak yazar.
///
/// Güvenlik notları:
/// - Sadece https ve kaynağa göre izin verilen alan adlarından indirilir (yönlendirmeler de denetlenir).
/// - Çerez/önbellek tutmayan geçici (ephemeral) oturum kullanılır.
/// - Boyut ve piksel sınırı var; sadece yaygın resim biçimleri çözülür (ImageIO saldırı yüzeyini daraltmak için).
enum ArtworkStore {
    static let maxDownloadBytes = 10 * 1024 * 1024
    /// Apple Music'ten AppleScript ile gelen orijinal kapaklar büyük PNG olabilir
    static let maxImageBytes = 30 * 1024 * 1024
    private static let maxPixels = 50_000_000
    private static let thumbnailPixels = 360

    private static let allowedImageTypes: Set<String> = [
        UTType.jpeg.identifier, UTType.png.identifier, UTType.webP.identifier,
        UTType.heic.identifier, UTType.heif.identifier,
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    // MARK: İndirme

    static func download(_ string: String, allowedHosts: [String]) async -> Data? {
        guard let url = validatedURL(string, allowedHosts: allowedHosts) else {
            NSLog("Plak: kapak adresi reddedildi (izin verilmeyen adres)")
            return nil
        }
        do {
            let (data, response) = try await session.data(for: URLRequest(url: url),
                                                         delegate: RedirectGuard(allowedHosts: allowedHosts))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let finalURL = http.url, isAllowed(finalURL, allowedHosts: allowedHosts),
                  data.count <= maxDownloadBytes
            else { return nil }
            return data
        } catch {
            return nil
        }
    }

    /// http → https'e yükseltir; https dışı şemaları (file:, data: …) ve listede olmayan alan adlarını reddeder.
    static func validatedURL(_ string: String, allowedHosts: [String]) -> URL? {
        var str = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.lowercased().hasPrefix("http://") { str = "https://" + str.dropFirst("http://".count) }
        guard let url = URL(string: str), isAllowed(url, allowedHosts: allowedHosts) else { return nil }
        return url
    }

    static func isAllowed(_ url: URL, allowedHosts: [String]) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), !host.isEmpty
        else { return false }
        return allowedHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: Kaydetme

    /// Ham resmi doğrular, küçültüp JPEG olarak yazar. Klasördeki dosya adını döndürür.
    static func saveThumbnail(_ data: Data) -> String? {
        guard !data.isEmpty, data.count <= maxImageBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?, allowedImageTypes.contains(type),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width * height <= maxPixels
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        do { try Shared.ensureDirectory() } catch { return nil }
        let name = "artwork-\(UUID().uuidString.prefix(8)).jpg"
        let dest = Shared.directory.appendingPathComponent(name)
        guard let out = CGImageDestinationCreateWithURL(dest as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(out) ? name : nil
    }

    static func removeOld(keeping keep: String?) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: Shared.directory.path) else { return }
        for file in files where Shared.isValidArtworkName(file) && file != keep {
            try? fm.removeItem(at: Shared.directory.appendingPathComponent(file))
        }
    }
}

/// Yönlendirmeleri de aynı kurallarla denetler (izinli bir adres başka bir yere yönlendiremesin).
private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    let allowedHosts: [String]

    init(allowedHosts: [String]) { self.allowedHosts = allowedHosts }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, ArtworkStore.isAllowed(url, allowedHosts: allowedHosts) else { return nil }
        return request
    }
}
