import AppKit
import SwiftUI

/// Site simgeleri için ortak önbellek.
///
/// Eskiden komut çubuğu, kitaplık ve paneller simgeleri `AsyncImage` ile her görünüşte yeniden
/// indiriyordu: komut çubuğunda her tuşta aynı simgeler tekrar istenip satırlar titriyordu.
/// Artık her adres bir kez indirilir, bellekte tutulur; aynı anda gelen istekler tek indirmede birleşir,
/// bulunamayan simgeler bir süre yeniden denenmez.
@MainActor
final class FaviconCache {
    static let shared = FaviconCache()

    private let images = NSCache<NSString, NSImage>()
    private var inFlight: [String: Task<NSImage?, Never>] = [:]
    private var failures: [String: Date] = [:]
    private nonisolated static let maxBytes = 1_000_000

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 8
        // Simge isteği çerez taşımaz ve bırakmaz: siteler alanlar arasında bu yoldan eşleştirme yapamaz.
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpAdditionalHeaders = ["Accept": "image/*"]
        return URLSession(configuration: configuration)
    }()

    /// Gizli pencereler için: diske önbellek ya da çerez yazmayan oturum.
    private let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        return URLSession(configuration: configuration)
    }()

    private init() {
        images.countLimit = 400
    }

    /// Sınırı aşan dosya sonuna kadar indirilmez.
    private nonisolated static func download(_ url: URL, with session: URLSession) async -> Data? {
        if url.scheme?.lowercased() == "data" { return try? await session.data(from: url).0 }
        guard let (bytes, response) = try? await session.bytes(from: url) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { bytes.task.cancel(); return nil }
        guard response.expectedContentLength <= Int64(maxBytes) else { bytes.task.cancel(); return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { bytes.task.cancel(); return nil }
            }
        } catch { return nil }
        return data
    }

    /// Sitenin kök favicon adresi (port korunur: "http://localhost:3000/favicon.ico").
    static func rootIcon(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil else { return nil }
        return URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL
    }

    func cached(_ url: URL?) -> NSImage? {
        url.flatMap { images.object(forKey: $0.absoluteString as NSString) }
    }

    /// Simgeyi getirir. Yalnızca http(s) ve data adresleri kabul edilir: sayfa bir simge adresi olarak
    /// file:// ya da başka bir şema verirse Mira yerel dosya okumaz.
    func image(for url: URL?, isPrivate: Bool = false) async -> NSImage? {
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https", "data"].contains(scheme) else { return nil }
        let key = url.absoluteString
        if !isPrivate, let image = images.object(forKey: key as NSString) { return image }
        if !isPrivate, let failed = failures[key], Date().timeIntervalSince(failed) < 600 { return nil }
        if !isPrivate, let task = inFlight[key] { return await task.value }

        let session = isPrivate ? privateSession : session
        let task = Task<NSImage?, Never> {
            guard let data = await Self.download(url, with: session) else { return nil }
            return NSImage(data: data)
        }
        if !isPrivate { inFlight[key] = task }
        let image = await task.value
        if !isPrivate {
            inFlight[key] = nil
            if let image {
                images.setObject(image, forKey: key as NSString)
            } else {
                failures[key] = Date()
            }
        }
        return image
    }
}

/// Önbellekli site simgesi; yüklenemezse verilen yedek görünüm.
struct SiteFavicon<Fallback: View>: View {
    let url: URL?
    var cornerRadius: CGFloat = 3
    @ViewBuilder let fallback: () -> Fallback
    @ViewState private var image: NSImage?

    init(url: URL?, cornerRadius: CGFloat = 3, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.cornerRadius = cornerRadius
        self.fallback = fallback
        // Önbellekte varsa ilk karede gösterilir: satır yeniden çizilirken simge yanıp sönmez.
        _image = ViewState(wrappedValue: FaviconCache.shared.cached(url.flatMap(FaviconCache.rootIcon)))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                fallback()
            }
        }
        .task(id: url) {
            let icon = url.flatMap(FaviconCache.rootIcon)
            if let cached = FaviconCache.shared.cached(icon) { image = cached; return }
            image = await FaviconCache.shared.image(for: icon)
        }
    }
}
