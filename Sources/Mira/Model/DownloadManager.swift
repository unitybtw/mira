import AppKit
import Combine
import SwiftUI
import WebKit

/// Kitaplıkta görünen tek bir indirme.
@MainActor
final class DownloadItem: ObservableObject, Identifiable {
    enum State: Equatable { case running, paused, finished, failed, cancelled }

    let id = UUID()
    @Published fileprivate(set) var destination: URL
    let startedAt = Date()
    @Published fileprivate(set) var progress = 0.0
    fileprivate(set) var receivedBytes: Int64 = 0
    /// Sunucu boyutu bildirmediyse 0.
    fileprivate(set) var totalBytes: Int64 = 0
    fileprivate(set) var secondsLeft: Double?
    private var speed: Double?
    private var sample: (date: Date, bytes: Int64)?
    @Published fileprivate(set) var state = State.running
    fileprivate weak var download: WKDownload?
    fileprivate var observation: AnyCancellable?
    /// Karantina kaydı için: dosyanın indirildiği adres ve indirmeyi başlatan sayfa.
    fileprivate(set) var sourceURL: URL?
    fileprivate var pageURL: URL?
    fileprivate var isPrivate = false
    /// Diskteki yarım dosya sürdürülebilir durumda.
    fileprivate var isResumable = false
    /// Sürdürürken: eldeki dosyanın boyutu ve yeni parçanın yazıldığı geçici dosya.
    fileprivate var baseBytes: Int64 = 0
    fileprivate var partFile: URL?
    /// Dosyanın sunucuda değişmediğini kanıtlayan işaret (ETag ya da Last-Modified).
    fileprivate var validator: String?
    /// Sunucunun bildirdiği tam boyut; sürdürülen dosyanın eksiksiz olduğu bununla doğrulanır.
    fileprivate var expectedBytes: Int64?
    fileprivate var request: URLRequest?
    fileprivate var dataStore: WKWebsiteDataStore?
    /// Sürdürülen indirmeyi başlatan görünmez web görünümü: indirmeyi açan sekme kapanmış olabilir.
    fileprivate var carrier: WKWebView?
    /// Son baytlar diske yazılırken "sürdür"e basıldı.
    fileprivate var resumesWhenReady = false
    fileprivate var isSettling = false
    /// Sunucu kaldığı yerden devam etmeyi destekliyor mu; desteklemiyorsa duraklatmak indirileni çöpe atardı.
    @Published fileprivate(set) var canPause = false

    /// Yarıda kalan indirme sürdürülebilir ya da baştan başlatılabilir mi.
    var canRestart: Bool {
        guard state == .paused || state == .failed || state == .cancelled else { return false }
        return (request?.httpMethod ?? "GET") == "GET" && request?.url != nil
    }
    var hasResumePoint: Bool { isResumable || isSettling }

    var filename: String { destination.lastPathComponent }

    init(destination: URL, download: WKDownload) {
        self.destination = destination
        self.download = download
    }

    func cancel() {
        download?.cancel { _ in }
        observation = nil
        isResumable = false
        resumesWhenReady = false
        state = .cancelled
    }

    /// Yarım dosya İndirilenler'de tam dosya gibi durmasın. Yalnızca bu indirmenin kendi oluşturduğu dosya silinir.
    fileprivate func removePartialFile() {
        guard state != .finished, hasWrittenFile else { return }
        hasWrittenFile = false
        isResumable = false
        try? FileManager.default.removeItem(at: destination)
        removePart()
    }

    fileprivate func removePart() {
        if let partFile { try? FileManager.default.removeItem(at: partFile) }
        partFile = nil
    }
    fileprivate var hasWrittenFile = false

    /// Hız, ani iniş çıkışlarda kalan süre zıplamasın diye yumuşatılarak ölçülür.
    fileprivate func measure(_ progress: Progress) {
        receivedBytes = baseBytes + progress.completedUnitCount
        totalBytes = progress.totalUnitCount > 0 ? baseBytes + progress.totalUnitCount : 0
        self.progress = totalBytes > 0 ? min(1, Double(receivedBytes) / Double(totalBytes)) : 0
        let now = Date()
        guard let sample else { self.sample = (now, receivedBytes); return }
        let elapsed = now.timeIntervalSince(sample.date)
        guard elapsed >= 1 else { return }
        let current = Double(max(0, receivedBytes - sample.bytes)) / elapsed
        speed = speed.map { $0 * 0.7 + current * 0.3 } ?? current
        self.sample = (now, receivedBytes)
        secondsLeft = speed.flatMap { $0 > 1 && totalBytes > receivedBytes ? Double(totalBytes - receivedBytes) / $0 : nil }
    }

    fileprivate func resetSpeed() {
        sample = nil
        speed = nil
        secondsLeft = nil
    }

    /// "12,4 MB of 80 MB, 8 sec left"
    var statusText: String {
        let size = totalBytes > 0
            ? "\(Self.bytes(receivedBytes)) of \(Self.bytes(totalBytes))"
            : Self.bytes(receivedBytes)
        switch state {
        case .running:
            guard receivedBytes > 0 else { return "Starting…" }
            return secondsLeft.map { "\(size), \(Self.timeLeft($0))" } ?? size
        case .paused: return "Paused at \(size)"
        case .finished: return receivedBytes > 0 ? Self.bytes(receivedBytes) : "Completed"
        case .failed: return hasResumePoint && receivedBytes > 0 ? "Interrupted at \(size)" : "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    private static let byteStyle = ByteCountFormatStyle(style: .file, spellsOutZero: false, locale: Locale(identifier: "en_US"))
    private static func bytes(_ count: Int64) -> String { byteStyle.format(count) }

    static func timeLeft(_ seconds: Double) -> String {
        if seconds < 60 { return "\(max(1, Int(seconds.rounded(.up)))) sec left" }
        if seconds < 3600 { return "\(Int((seconds / 60).rounded(.up))) min left" }
        return "\(Int(seconds / 3600)) hr \(Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)) min left"
    }
}

/// İndirmeleri ~/Downloads klasörüne, aynı ad varsa numaralandırarak kaydeder ve listeler.
@MainActor
final class DownloadManager: NSObject, ObservableObject, WKDownloadDelegate {
    static let shared = DownloadManager()

    @Published private(set) var items: [DownloadItem] = []
    /// Gizli penceredeki indirmenin durumu: yalnızca o pencerede kısa süre görünür. Listeye, diske ya da
    /// ana pencereye yazılmaz.
    @Published private(set) var privateNotice: PrivateNotice?
    private var noticeTask: Task<Void, Never>?

    struct PrivateNotice {
        weak var webView: WKWebView?
        let toast: Toast
    }

    private func notify(_ item: DownloadItem, _ webView: WKWebView?, _ message: String, icon: String) {
        notify(message, icon: icon, in: webView, isPrivate: item.isPrivate)
    }

    func notify(_ message: String, icon: String, in webView: WKWebView?, isPrivate: Bool) {
        guard isPrivate else { store?.showToast(message, icon: icon); return }
        noticeTask?.cancel()
        withAnimation(BrowserStore.snappy) {
            privateNotice = PrivateNotice(webView: webView, toast: Toast(message: message, icon: icon))
        }
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.privateNotice = nil }
        }
    }
    weak var store: BrowserStore?
    private var itemsByDownload: [ObjectIdentifier: DownloadItem] = [:]

    var hasActiveDownloads: Bool { items.contains { $0.state == .running } }
    /// Gizli pencerelerdekiler ve duraklatılanlar dahil: Mira kapanırsa yarıda kalacak indirme sayısı.
    var unfinishedCount: Int { unfinished.count }
    private var unfinished: [DownloadItem] {
        itemsByDownload.values.filter { $0.state == .running } + items.filter { $0.state == .paused }
    }

    /// Mira kapanırken: liste saklanmadığı için yarım dosyalar bir daha sürdürülemez.
    func discardUnfinished() {
        (unfinished + items.filter { $0.state == .failed }).forEach { $0.removePartialFile() }
    }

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
                                              "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{200E}", "\u{200F}",
                                              "\u{061C}", "\u{200B}", "\u{2028}", "\u{2029}", "\u{2060}", "\u{FEFF}"]
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars where !invisible.contains(scalar) && scalar.value >= 0x20 && scalar.value != 0x7F {
            scalars.append(scalar == "/" || scalar == ":" || scalar == "\\" ? "-" : scalar)
        }
        var name = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "download" }
        if name.utf8.count > 220 {
            var ext = (name as NSString).pathExtension
            if ext.utf8.count > 24 { ext = String(ext.prefix(24)) }
            var stem = (name as NSString).deletingPathExtension
            let maxStemBytes = max(16, 220 - ext.utf8.count - (ext.isEmpty ? 0 : 1))
            while stem.utf8.count > maxStemBytes && !stem.isEmpty { stem.removeLast() }
            if stem.isEmpty { stem = "download" }
            name = ext.isEmpty ? stem : "\(stem).\(ext)"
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

    /// Tıklama olmadan art arda başlayan indirmeler; kullanıcı izin verene kadar diske bir şey yazılmaz.
    private var unclaimed: [ObjectIdentifier: UnclaimedDownload] = [:]
    private struct UnclaimedDownload {
        weak var page: BrowserTab?
        /// İndirmeyi başlatan site.
        let host: String
    }

    /// Bir sayfanın başlattığı indirme. `page` verilirse inmeden önce o sayfada sorulur.
    func adopt(_ download: WKDownload, askingFor page: BrowserTab? = nil, host: String = "") {
        download.delegate = self
        if let page { unclaimed[ObjectIdentifier(download)] = UnclaimedDownload(page: page, host: host) }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let resumed = itemsByDownload[ObjectIdentifier(download)]
        if let claim = unclaimed.removeValue(forKey: ObjectIdentifier(download)) {
            guard let page = claim.page, await page.confirmDownload(from: claim.host) else { return nil }
        }
        if let resumed {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if resumed.baseBytes > 0, status == 206, Self.rangeStart(response) == resumed.baseBytes {
                let part = FileManager.default.temporaryDirectory.appendingPathComponent("mira-\(UUID().uuidString).part")
                resumed.partFile = part
                return part
            }
            // Hata sayfası dosya diye kaydedilmez (oturum kapanmış, bağlantının süresi dolmuş).
            guard status == 200 else { return nil }
            // Dosya sunucuda değişmiş: eldeki parça işe yaramaz, baştan iner.
            resumed.removePartialFile()
            resumed.baseBytes = 0
        }
        let fileManager = FileManager.default
        let folder = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = Self.safeFilename(suggestedFilename) as NSString
        let base = name.deletingPathExtension
        let ext = name.pathExtension

        // Duraklatılmış indirmelerin adı da ayrılmıştır: sürünce aynı dosyaya yazacaklar.
        let activeDestinations = Set(itemsByDownload.values.filter { $0 !== resumed }.map(\.destination))
            .union(items.filter { $0.state == .paused || $0.hasResumePoint }.map(\.destination))
            .union(clearing)
        var destination = folder.appendingPathComponent(name as String)
        var counter = 1
        while fileManager.fileExists(atPath: destination.path) || activeDestinations.contains(destination) {
            let numbered = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            destination = folder.appendingPathComponent(numbered)
            counter += 1
        }

        // Yeniden başlatılan indirme listedeki yerini korur.
        if let resumed {
            resumed.destination = destination
            prepare(resumed, response)
            return destination
        }

        let isPrivate = download.webView?.configuration.websiteDataStore.isPersistent == false
        let item = DownloadItem(destination: destination, download: download)
        item.isPrivate = isPrivate
        item.sourceURL = isPrivate ? nil : (response.url ?? download.originalRequest?.url)
        item.pageURL = isPrivate ? nil : download.webView?.committedURL
        if !isPrivate {
            item.request = download.originalRequest
            item.dataStore = download.webView?.configuration.websiteDataStore
        }
        prepare(item, response)
        observe(download, for: item)
        if !isPrivate { items.insert(item, at: 0) }
        notify(item, download.webView, "Downloading \(item.filename)", icon: "arrow.down.circle")
        return destination
    }

    private func prepare(_ item: DownloadItem, _ response: URLResponse) {
        item.hasWrittenFile = true
        item.validator = item.isPrivate ? nil : Self.validator(response)
        item.canPause = item.validator != nil
        item.expectedBytes = item.canPause && response.expectedContentLength > 0 ? response.expectedContentLength : nil
    }

    /// Sürdürmek için sunucunun parça isteğini kabul etmesi ve dosyanın değişmediğini kanıtlayabilmesi gerekir.
    /// Sıkıştırılmış aktarımda diskteki boyutla sunucunun saydığı farklıdır; kalınan yer bilinemez.
    private static func validator(_ response: URLResponse) -> String? {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              ["", "identity"].contains(http.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? ""),
              http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") == true else { return nil }
        // Zayıf ETag (W/…) dosyanın bayt bayt aynı olduğunu kanıtlamaz.
        if let tag = http.value(forHTTPHeaderField: "ETag"), !tag.hasPrefix("W/") { return tag }
        return http.value(forHTTPHeaderField: "Last-Modified")
    }

    /// "bytes 1000-4999/5000" → 1000
    private static func rangeStart(_ response: URLResponse) -> Int64? {
        guard let range = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Range")?.lowercased(),
              range.hasPrefix("bytes ") else { return nil }
        return range.dropFirst(6).split(separator: "-").first.flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
    }

    private func observe(_ download: WKDownload, for item: DownloadItem) {
        let progress = download.progress
        item.download = download
        item.resetSpeed()
        item.observation = progress.publisher(for: \.completedUnitCount)
            .throttle(for: .milliseconds(150), scheduler: RunLoop.main, latest: true)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let item, item.state == .running else { return }
                    item.measure(progress)
                    self?.objectWillChange.send()
                }
            }
        itemsByDownload[ObjectIdentifier(download)] = item
    }

    // MARK: - Duraklatma ve sürdürme

    func pause(_ item: DownloadItem) {
        guard item.state == .running, item.canPause, let download = item.download else { return }
        itemsByDownload.removeValue(forKey: ObjectIdentifier(download))
        item.observation = nil
        item.isSettling = true
        item.state = .paused
        objectWillChange.send()
        download.cancel { [weak self, weak item] _ in
            Task { @MainActor in
                guard let self, let item else { return }
                await self.settle(item)
                guard item.state == .paused else { return }
                if !item.isResumable { item.state = .failed }
                self.resumeIfAsked(item)
                self.objectWillChange.send()
            }
        }
    }

    /// Son baytların diske inmesini bekler, inen parçayı dosyaya ekler ve sürdürülecek hale getirir.
    ///
    /// WebKit'in kendi sürdürme kaydı kullanılmaz: daha önce sürdürülmüş bir indirme yeniden duraklatılınca
    /// kaldığı yeri yanlış yazıyor (önceki başlangıcı iki kez topluyor) ve dosyanın ortasında boşluk kalıyor.
    private func settle(_ item: DownloadItem) async {
        item.isSettling = true
        defer { item.isSettling = false }
        func size() -> Int64 { Self.size(of: item.partFile ?? item.destination) }
        var last = size(), steady = 0
        for _ in 0..<20 where steady < 2 {
            try? await Task.sleep(for: .milliseconds(100))
            let now = size()
            steady = now == last ? steady + 1 : 0
            last = now
        }
        guard item.state != .cancelled else { return }
        let isMerged = await mergePart(of: item)
        guard item.state != .cancelled else { return }
        if isMerged, item.validator != nil, item.hasWrittenFile, Self.size(of: item.destination) > 0 {
            item.isResumable = true
        } else {
            item.removePartialFile()
        }
    }

    /// Sürdürülürken ayrı dosyaya inen parçayı asıl dosyanın sonuna ekler.
    private func mergePart(of item: DownloadItem) async -> Bool {
        guard let part = item.partFile else { return true }
        let destination = item.destination
        let base = item.baseBytes
        let isMerged = await Task.detached(priority: .userInitiated) {
            Self.append(part, to: destination, at: base)
        }.value
        item.removePart()
        return isMerged
    }

    private nonisolated static func append(_ part: URL, to destination: URL, at offset: Int64) -> Bool {
        // Hiç bayt gelmeden durdurulduysa parça dosyası oluşmamıştır.
        guard FileManager.default.fileExists(atPath: part.path) else { return true }
        do {
            let input = try FileHandle(forReadingFrom: part)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            guard try output.seekToEnd() >= UInt64(offset) else { return false }
            try output.truncate(atOffset: UInt64(offset))
            while try autoreleasepool(invoking: {
                guard let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                try output.write(contentsOf: chunk)
                return true
            }) {}
            return true
        } catch {
            return false
        }
    }

    private nonisolated static func size(of file: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int64 ?? 0
    }

    private func resumeIfAsked(_ item: DownloadItem) {
        guard item.resumesWhenReady else { return }
        item.resumesWhenReady = false
        resume(item)
    }

    /// Yalnızca eksik kısmı ister (Range); dosya sunucuda değiştiyse (If-Range) ya da elde parça yoksa baştan indirir.
    func resume(_ item: DownloadItem) {
        guard item.canRestart else { return }
        if item.isSettling { item.resumesWhenReady = true; return }
        guard var request = item.request else { return }

        item.baseBytes = 0
        if item.isResumable {
            item.baseBytes = Self.size(of: item.destination)
        }
        if item.baseBytes > 0, let validator = item.validator {
            request.setValue("bytes=\(item.baseBytes)-", forHTTPHeaderField: "Range")
            request.setValue(validator, forHTTPHeaderField: "If-Range")
            request.cachePolicy = .reloadIgnoringLocalCacheData
        } else {
            item.progress = 0
            item.receivedBytes = 0
        }
        item.isResumable = false

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = item.dataStore ?? .default()
        let carrier = WKWebView(frame: .zero, configuration: configuration)
        item.carrier = carrier
        item.state = .running
        objectWillChange.send()
        carrier.startDownload(using: request) { [weak self, weak item] download in
            guard let self, let item, item.state == .running else {
                download.cancel { _ in }
                return
            }
            download.delegate = self
            self.observe(download, for: item)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = itemsByDownload[ObjectIdentifier(download)] else { return }
        item.observation = nil
        item.measure(download.progress)
        guard item.baseBytes > 0 else { complete(item, download); return }
        // Eklenen parçayla birlikte boyut tutmuyorsa bozuk dosya "tamamlandı" diye verilmez.
        Task { @MainActor in
            let isMerged = await mergePart(of: item)
            guard item.state == .running else { return }
            if isMerged, item.expectedBytes == nil || Self.size(of: item.destination) == item.expectedBytes {
                complete(item, download)
            } else {
                itemsByDownload.removeValue(forKey: ObjectIdentifier(download))
                item.removePartialFile()
                item.carrier = nil
                item.receivedBytes = 0
                item.state = .failed
                objectWillChange.send()
                notify(item, download.webView, "Download came out damaged. Download it again from the Library.", icon: "exclamationmark.triangle")
            }
        }
    }

    private func complete(_ item: DownloadItem, _ download: WKDownload) {
        itemsByDownload.removeValue(forKey: ObjectIdentifier(download))
        item.progress = 1
        item.carrier = nil
        item.state = .finished
        Self.quarantine(item.destination, source: item.sourceURL, page: item.pageURL)
        objectWillChange.send()
        notify(item, download.webView, "Downloaded \(item.filename)", icon: "checkmark.circle")
        NSApp.requestUserAttention(.informationalRequest)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        unclaimed.removeValue(forKey: ObjectIdentifier(download))?.page?.forgetDownload()
        guard let item = itemsByDownload.removeValue(forKey: ObjectIdentifier(download)) else { return }
        item.observation = nil
        item.carrier = nil
        if item.state != .cancelled {
            item.state = .failed
            let webView = download.webView
            Task { @MainActor in
                await settle(item)
                guard item.state == .failed else { return }
                if item.resumesWhenReady { resumeIfAsked(item); return }
                notify(item, webView, !item.isResumable ? "Download failed" : "Download interrupted. Resume it from the Library.",
                       icon: "exclamationmark.triangle")
                objectWillChange.send()
            }
        }
        objectWillChange.send()
    }

    /// İptal edilen indirmelerin silinmekte olan yarım dosyaları; adları o sırada yeniden kullanılmaz.
    private var clearing: Set<URL> = []

    /// WebKit iptalden sonra son parçayı yazabiliyor: dosya hemen ve kısa süre sonra bir kez daha silinir.
    private func clearPartialFile(of item: DownloadItem) {
        guard item.state != .finished, item.hasWrittenFile else { return }
        let file = item.destination
        clearing.insert(file)
        item.removePartialFile()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            try? FileManager.default.removeItem(at: file)
            clearing.remove(file)
        }
    }

    func cancel(_ item: DownloadItem) {
        if let download = item.download { itemsByDownload.removeValue(forKey: ObjectIdentifier(download)) }
        item.cancel()
        clearPartialFile(of: item)
        item.carrier = nil
        objectWillChange.send()
    }

    func remove(_ item: DownloadItem) {
        if item.state == .running || item.state == .paused { cancel(item) }
        clearPartialFile(of: item)
        items.removeAll { $0.id == item.id }
    }

    func clearFinished() {
        let cleared = items.filter { $0.state != .running && $0.state != .paused }
        cleared.forEach(clearPartialFile)
        items.removeAll { item in cleared.contains { $0 === item } }
    }
}
