import CryptoKit
import SwiftUI

/// Eklentinin geldiği mağaza ve oradaki kimliği. Kurulu mu, yeni sürümü var mı sorularının anahtarı budur.
struct ExtensionOrigin: Hashable, Codable, Sendable {
    enum Source: String, Codable, Sendable { case firefox, chrome }

    let source: Source
    /// Firefox'ta adresteki kısa ad ("darkreader"), Chrome'da 32 harflik kimlik.
    let key: String

    /// Kısa ad, sayı ya da "ad@site" biçimindeki kimlik; "/" ya da ".." içeren adres kabul edilmez.
    private static let firefoxKey = #/[\w~@{}+\-][\w~@{}+.\-]*/#
    private static let chromeID = #/[a-p]{32}/#

    /// Adres bir mağazanın eklenti sayfasıysa eklentiyi döndürür.
    init?(pageURL: URL?) {
        guard let pageURL, pageURL.scheme == "https", let host = pageURL.host()?.lowercased() else { return nil }
        let parts = pageURL.pathComponents
        switch host {
        case "addons.mozilla.org":
            guard let index = parts.firstIndex(of: "addon"), parts.indices.contains(index + 1),
                  parts[index + 1].wholeMatch(of: Self.firefoxKey) != nil else { return nil }
            self.init(source: .firefox, key: parts[index + 1])
        case "chromewebstore.google.com", "chrome.google.com":
            guard parts.contains("detail"), let id = parts.last(where: { $0.wholeMatch(of: Self.chromeID) != nil }) else { return nil }
            self.init(source: .chrome, key: id)
        default:
            return nil
        }
    }

    init(source: Source, key: String) {
        self.source = source
        self.key = key
    }
}

/// Mağaza aramasında çıkan bir eklenti.
struct ExtensionListing: Identifiable, Sendable {
    let origin: ExtensionOrigin
    let name: String
    let author: String
    let summary: String
    let users: Int
    let iconURL: URL?
    /// Safari'nin motorunda bulunmayan izinler istiyor; bazı özellikleri çalışmayabilir.
    let isLimited: Bool

    var id: ExtensionOrigin { origin }
}

/// Eklentileri Firefox'un ve Chrome'un mağazasından indirir. Dosyalar yalnızca mağazaların kendi sunucularından gelir,
/// mağazanın bildirdiği SHA-256 özetiyle karşılaştırılır; kurmadan önce ExtensionManager izinleri gösterip sorar.
@MainActor
final class ExtensionStore: ObservableObject {
    static let shared = ExtensionStore()

    enum Activity: Equatable {
        case downloading(Double)
        case installing
        case failed(String)
    }

    @Published private(set) var activities: [ExtensionOrigin: Activity] = [:]
    /// Yeni sürümü bulunan eklentiler.
    @Published private(set) var updates: [ExtensionOrigin: String] = [:]
    @Published private(set) var isCheckingUpdates = false

    static let firefoxPage = URL(string: "https://addons.mozilla.org/firefox/extensions/")!
    static let chromePage = URL(string: "https://chromewebstore.google.com/category/extensions")!

    /// Çerezsiz ve önbelleksiz: mağazalar istekleri kullanıcının oturumuyla eşleştiremez.
    private nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()
    private nonisolated static let maxSize = 250_000_000

    /// WebKit'in eklentilere sunmadığı, eksikliği eklentinin işini doğrudan etkileyen izinler.
    nonisolated static let unsupportedPermissions: Set<String> = [
        "webRequestBlocking", "webRequestFilterResponse", "proxy", "debugger", "tabCapture", "desktopCapture",
        "contextualIdentities", "sessions", "history", "bookmarks", "downloads", "topSites", "management", "sidePanel",
        "offscreen", "identity", "browsingData", "tabGroups", "privacy", "nativeMessaging",
    ]

    // MARK: - Arama

    /// Boş aramada Mozilla'nın incelediği "önerilen" eklentiler gelir; onlardan Mira'da eksik çalışacaklar elenir.
    func search(_ text: String) async throws -> [ExtensionListing] {
        var query = [
            URLQueryItem(name: "app", value: "firefox"), URLQueryItem(name: "type", value: "extension"),
            URLQueryItem(name: "lang", value: "en-US"), URLQueryItem(name: "page_size", value: "25"),
        ]
        if text.isEmpty {
            query += [URLQueryItem(name: "promoted", value: "recommended"), URLQueryItem(name: "sort", value: "users")]
        } else {
            query.append(URLQueryItem(name: "q", value: String(text.prefix(100))))
        }
        guard let url = URL(string: "https://addons.mozilla.org/api/v5/addons/search/")?.appending(queryItems: query) else { return [] }
        let page = try await Self.json(SearchPage.self, from: url)
        let listings = page.results.map { addon in
            ExtensionListing(
                origin: ExtensionOrigin(source: .firefox, key: addon.slug),
                name: addon.name?.text ?? addon.slug,
                author: addon.authors?.first?.name ?? "",
                summary: addon.summary?.text ?? "",
                users: addon.average_daily_users ?? 0,
                iconURL: addon.icon_url,
                isLimited: !Self.unsupportedPermissions.isDisjoint(with: addon.current_version?.file.permissions ?? [])
            )
        }
        return text.isEmpty ? Array(listings.filter { !$0.isLimited }.prefix(12)) : listings
    }

    // MARK: - Kurma ve güncelleme

    /// İndirir, doğrular ve kurar. Zaten kuruluysa aynı ayarlarla yeni sürüme geçirir.
    func install(_ origin: ExtensionOrigin) {
        switch activities[origin] {
        case .downloading, .installing: return
        case .failed, nil: break
        }
        activities[origin] = .downloading(0)
        Task {
            var folder: URL?
            do {
                let package = try await Self.package(for: origin)
                let file = try await Self.download(package, source: origin.source) { value in
                    Task { @MainActor in
                        if case .downloading = ExtensionStore.shared.activities[origin] {
                            ExtensionStore.shared.activities[origin] = .downloading(value)
                        }
                    }
                }
                folder = file.deletingLastPathComponent()
                withAnimation(BrowserStore.snappy) { activities[origin] = .installing }
                if try await ExtensionManager.shared.install(from: file, origin: origin) { updates[origin] = nil }
                withAnimation(BrowserStore.snappy) { activities[origin] = nil }
            } catch {
                withAnimation(BrowserStore.snappy) { activities[origin] = .failed(Self.message(for: error)) }
            }
            if let folder { try? FileManager.default.removeItem(at: folder) }
        }
    }

    /// Yalnızca kullanıcı Ayarlar > Extensions'ı açınca ya da düğmeye basınca çalışır; arka planda istek atılmaz.
    func checkForUpdates() async {
        let installed = ExtensionManager.shared.installed.compactMap { item in
            item.origin.map { ($0, item.context.webExtension.version ?? "0") }
        }
        guard !installed.isEmpty, !isCheckingUpdates else { return }
        isCheckingUpdates = true
        let found = await withTaskGroup(of: (ExtensionOrigin, String)?.self) { group in
            for (origin, current) in installed {
                group.addTask {
                    guard let latest = try? await Self.package(for: origin).version,
                          latest.compare(current, options: .numeric) == .orderedDescending else { return nil }
                    return (origin, latest)
                }
            }
            return await group.reduce(into: [ExtensionOrigin: String]()) { result, item in
                if let item { result[item.0] = item.1 }
            }
        }
        withAnimation(BrowserStore.snappy) { updates = found }
        isCheckingUpdates = false
    }

    func forget(_ origin: ExtensionOrigin) {
        updates[origin] = nil
        activities[origin] = nil
    }

    // MARK: - Mağazalar

    private struct Package: Sendable {
        let url: URL
        let version: String
        let sha256: String
    }

    private nonisolated static func package(for origin: ExtensionOrigin) async throws -> Package {
        switch origin.source {
        case .firefox:
            guard let base = URL(string: "https://addons.mozilla.org/api/v5/addons/addon/") else { throw StoreError.notFound }
            let addon = try await json(Addon.self, from: base.appending(components: origin.key, ""))
            guard addon.type == "extension" else { throw StoreError.notExtension }
            guard let version = addon.current_version, version.file.hash.hasPrefix("sha256:") else { throw StoreError.notFound }
            return Package(url: version.file.url, version: version.version, sha256: String(version.file.hash.dropFirst(7)))

        case .chrome:
            // Chrome'un kendi güncelleme servisi: sürümü, dosyanın adresini ve özetini verir.
            let address = "https://clients2.google.com/service/update2/crx?response=updatecheck&prodversion=140.0.0.0"
                + "&acceptformat=crx3&x=id%3D\(origin.key)%26v%3D0%26uc"
            guard let url = URL(string: address) else { throw StoreError.notFound }
            let xml = String(decoding: try await data(from: url), as: UTF8.self)
            guard let tag = xml.firstMatch(of: #/<updatecheck [^>]*>/#)?.output,
                  let codebase = tag.firstMatch(of: #/codebase="([^"]+)"/#)?.output.1,
                  let file = URL(string: codebase.replacingOccurrences(of: "&amp;", with: "&")),
                  let version = tag.firstMatch(of: #/\sversion="([^"]+)"/#)?.output.1,
                  let hash = tag.firstMatch(of: #/hash_sha256="([0-9a-fA-F]{64})"/#)?.output.1 else { throw StoreError.notFound }
            return Package(url: file, version: String(version), sha256: String(hash).lowercased())
        }
    }

    private nonisolated static func isTrusted(_ url: URL?, source: ExtensionOrigin.Source) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return switch source {
        case .firefox: host == "addons.mozilla.org" || host == "addons.cdn.mozilla.net"
        case .chrome: host == "clients2.google.com" || host.hasSuffix(".googleusercontent.com")
        }
    }

    /// Dosyayı kendi geçici klasörüne indirir; özeti tutmayan dosya hiç açılmadan silinir.
    private nonisolated static func download(
        _ package: Package, source: ExtensionOrigin.Source, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard isTrusted(package.url, source: source) else { throw StoreError.untrusted }
        let (temporary, response) = try await session.download(from: package.url, delegate: ProgressObserver(onChange: progress))
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, isTrusted(response.url, source: source) else { throw StoreError.notFound }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, size <= maxSize else { throw StoreError.tooLarge }
        let digest = SHA256.hash(data: try Data(contentsOf: temporary, options: .mappedIfSafe))
        guard digest.map({ String(format: "%02x", $0) }).joined() == package.sha256.lowercased() else { throw StoreError.damaged }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(source == .chrome ? "extension.crx" : "extension.xpi")
        try FileManager.default.moveItem(at: temporary, to: file)
        return file
    }

    private nonisolated static func data(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw StoreError.notFound }
        return data
    }

    private nonisolated static func json<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        try JSONDecoder().decode(type, from: try await data(from: url))
    }

    nonisolated static func message(for error: Error) -> String {
        switch error {
        case let error as URLError where error.code == .notConnectedToInternet: "You're offline."
        case is URLError: "Couldn't reach the store. Try again."
        case is DecodingError: "The store sent an answer Mira couldn't read."
        default: error.localizedDescription
        }
    }

    private enum StoreError: LocalizedError {
        case notFound, notExtension, untrusted, damaged, tooLarge

        var errorDescription: String? {
            switch self {
            case .notFound: "The store doesn't offer this extension for download."
            case .notExtension: "This is a theme or language pack, not an extension."
            case .untrusted: "The download address doesn't belong to the store."
            case .damaged: "The downloaded file doesn't match the store's copy, so it wasn't added."
            case .tooLarge: "The file is empty or too large."
            }
        }
    }
}

/// İndirme ilerlemesini bildirir.
private final class ProgressObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onChange: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(onChange: @escaping @Sendable (Double) -> Void) { self.onChange = onChange }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [onChange] progress, _ in onChange(progress.fractionCompleted) }
    }
}

// MARK: - Mozilla'nın yanıt biçimi

private struct SearchPage: Decodable { let results: [Addon] }

private struct Addon: Decodable {
    struct Author: Decodable { let name: String }
    struct Version: Decodable { let version: String; let file: File }
    struct File: Decodable { let url: URL; let hash: String; let permissions: [String]? }

    let slug: String
    let type: String
    let name: LocalizedText?
    let summary: LocalizedText?
    let authors: [Author]?
    let icon_url: URL?
    let average_daily_users: Int?
    let current_version: Version?
}

/// {"en-US": "…", "de": null} biçimindeki metin; İngilizcesi yoksa eklentinin kendi dilindeki alınır.
private struct LocalizedText: Decodable {
    let text: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let plain = try? container.decode(String.self) { text = plain; return }
        let values = (try? container.decode([String: String?].self)) ?? [:]
        text = (values["en-US"] ?? nil) ?? values.filter { $0.key != "_default" }.sorted { $0.key < $1.key }.compactMap(\.value).first
    }
}
