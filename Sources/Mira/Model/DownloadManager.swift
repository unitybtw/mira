import AppKit
import Combine
import WebKit

/// Kitaplıkta görünen tek bir indirme.
@MainActor
final class DownloadItem: ObservableObject, Identifiable {
    enum State: Equatable { case running, finished, failed, cancelled }

    let id = UUID()
    let destination: URL
    let startedAt = Date()
    @Published fileprivate(set) var progress = 0.0
    @Published fileprivate(set) var state = State.running
    fileprivate weak var download: WKDownload?
    fileprivate var observation: AnyCancellable?
    /// Karantina kaydı için: dosyanın indirildiği adres ve indirmeyi başlatan sayfa.
    fileprivate var sourceURL: URL?
    fileprivate var pageURL: URL?

    var filename: String { destination.lastPathComponent }

    init(destination: URL, download: WKDownload) {
        self.destination = destination
        self.download = download
    }

    func cancel() {
        download?.cancel { _ in }
        observation = nil
        state = .cancelled
    }
}

/// İndirmeleri ~/Downloads klasörüne, aynı ad varsa numaralandırarak kaydeder ve listeler.
@MainActor
final class DownloadManager: NSObject, ObservableObject, WKDownloadDelegate {
    static let shared = DownloadManager()

    @Published private(set) var items: [DownloadItem] = []
    weak var store: BrowserStore?
    private var itemsByDownload: [ObjectIdentifier: DownloadItem] = [:]

    var hasActiveDownloads: Bool { items.contains { $0.state == .running } }

    /// Süren indirmelerin ortalama ilerlemesi (0…1).
    var activeProgress: Double {
        let running = items.filter { $0.state == .running }
        guard !running.isEmpty else { return 0 }
        return running.map(\.progress).reduce(0, +) / Double(running.count)
    }

    /// Sitenin önerdiği adı güvenli hale getirir: klasör ayırıcıları, görünmez yön karakterleri
    /// ("fatura\u{202E}fdp.app" gibi uzantı gizleme hileleri) ve baştaki nokta kaldırılır.
    static func safeFilename(_ raw: String) -> String {
        let invisible: Set<Unicode.Scalar> = ["\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
                                              "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{200E}", "\u{200F}"]
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars where !invisible.contains(scalar) && scalar.value >= 0x20 && scalar.value != 0x7F {
            scalars.append(scalar == "/" || scalar == ":" || scalar == "\\" ? "-" : scalar)
        }
        var name = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "download" }
        if name.count > 200 {
            let ext = (name as NSString).pathExtension
            name = String(name.prefix(180)) + (ext.isEmpty ? "" : "." + ext)
        }
        return name
    }

    /// İndirilen dosyaya macOS karantina işareti koyar: uygulama ve betikler açılırken Gatekeeper
    /// denetimi ve "İnternetten indirildi" uyarısı devreye girer (Safari ve Chrome da böyle yapar).
    static func quarantine(_ file: URL, source: URL?, page: URL?) {
        var properties: [String: Any] = [
            kLSQuarantineAgentNameKey as String: "Mira",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineTimeStampKey as String: Date(),
        ]
        if let source, ["http", "https"].contains(source.scheme ?? "") { properties[kLSQuarantineDataURLKey as String] = source }
        if let page, ["http", "https"].contains(page.scheme ?? "") { properties[kLSQuarantineOriginURLKey as String] = page }
        var values = URLResourceValues()
        values.quarantineProperties = properties
        var url = file
        try? url.setResourceValues(values)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let fileManager = FileManager.default
        let folder = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = Self.safeFilename(suggestedFilename) as NSString
        let base = name.deletingPathExtension
        let ext = name.pathExtension

        var destination = folder.appendingPathComponent(name as String)
        var counter = 1
        while fileManager.fileExists(atPath: destination.path) {
            let numbered = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            destination = folder.appendingPathComponent(numbered)
            counter += 1
        }

        let item = DownloadItem(destination: destination, download: download)
        item.sourceURL = response.url ?? download.originalRequest?.url
        item.pageURL = download.webView?.url
        item.observation = download.progress.publisher(for: \.fractionCompleted)
            .throttle(for: .milliseconds(150), scheduler: RunLoop.main, latest: true)
            .sink { [weak self, weak item] value in
                MainActor.assumeIsolated {
                    item?.progress = value
                    self?.objectWillChange.send()
                }
            }
        itemsByDownload[ObjectIdentifier(download)] = item
        items.insert(item, at: 0)
        store?.showToast("Downloading \(item.filename)", icon: "arrow.down.circle")
        return destination
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = itemsByDownload.removeValue(forKey: ObjectIdentifier(download)) else { return }
        item.observation = nil
        item.progress = 1
        item.state = .finished
        Self.quarantine(item.destination, source: item.sourceURL, page: item.pageURL)
        objectWillChange.send()
        store?.showToast("Downloaded \(item.filename)", icon: "checkmark.circle")
        NSApp.requestUserAttention(.informationalRequest)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let item = itemsByDownload.removeValue(forKey: ObjectIdentifier(download)) else { return }
        item.observation = nil
        if item.state != .cancelled {
            item.state = .failed
            store?.showToast("Download failed", icon: "exclamationmark.triangle")
        }
        objectWillChange.send()
    }

    func cancel(_ item: DownloadItem) {
        item.cancel()
        objectWillChange.send()
    }

    func remove(_ item: DownloadItem) {
        if item.state == .running { item.cancel() }
        items.removeAll { $0.id == item.id }
    }

    func clearFinished() {
        items.removeAll { $0.state != .running }
    }
}
