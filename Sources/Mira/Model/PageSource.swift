import AppKit
import UniformTypeIdentifiers
import WebKit

/// Sayfanın sunucudan geldiği haliyle kendisi: HTML, PDF, görsel…
struct PageSource: Sendable {
    let data: Data
    let type: String
    let encoding: String?

    var isHTML: Bool { type == "text/html" || type == "application/xhtml+xml" }

    /// Kaynak olarak okunabilir mi; görsel, video ve PDF'in metni yoktur.
    var isText: Bool {
        type.hasPrefix("text/") || type.hasSuffix("json") || type.hasSuffix("xml") || type.hasSuffix("javascript")
    }

    var text: String {
        if let encoding {
            let code = CFStringConvertIANACharSetNameToEncoding(encoding as CFString)
            if code != kCFStringEncodingInvalidId,
               let text = String(data: data, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(code))) { return text }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private typealias GetData = @convention(c) (NSObject, Selector, @escaping @convention(block) (Data?, Error?) -> Void) -> Void

    /// Sayfa sunucudan yeniden istenmez, form tekrar gönderilmez: WebKit'in elindeki dosya okunur. Web arşivindeki HTML
    /// betiklerin değiştirdiği haldir; asıl dosyayı yalnızca WebKit'in iç arayüzü verir, o yoksa arşivle yetinilir.
    @MainActor
    static func load(from webView: WKWebView) async -> PageSource? {
        let script = "return [document.contentType, document.characterSet];"
        let info = try? await webView.callAsyncJavaScript(script, contentWorld: .defaultClient) as? [String]
        let type = (info?.first ?? "text/html").lowercased(), encoding = info?.last
        let selector = NSSelectorFromString("_getMainResourceDataWithCompletionHandler:")
        if webView.responds(to: selector) {
            let get = unsafeBitCast(webView.method(for: selector), to: GetData.self)
            let data = await withCheckedContinuation { continuation in
                get(webView, selector) { data, _ in continuation.resume(returning: data) }
            }
            if let data { return PageSource(data: data, type: type, encoding: encoding) }
        }
        guard let archive = await archive(of: webView) else { return nil }
        // Büyük sayfaların arşivi onlarca MB olabilir; ana iş parçacığında çözülmez.
        return await Task.detached(priority: .userInitiated) {
            let plist = try? PropertyListSerialization.propertyList(from: archive, format: nil) as? [String: Any]
            let main = plist?["WebMainResource"] as? [String: Any]
            return (main?["WebResourceData"] as? Data).map {
                PageSource(data: $0, type: type, encoding: main?["WebResourceTextEncodingName"] as? String ?? encoding)
            }
        }.value
    }

    @MainActor
    static func archive(of webView: WKWebView) async -> Data? {
        await withCheckedContinuation { continuation in
            webView.createWebArchiveData { continuation.resume(returning: try? $0.get()) }
        }
    }
}

extension BrowserTab {
    private var canReadPage: Bool { isLoaded && failure == nil }

    /// Sayfayı web arşivi (resimleriyle tek dosya), PDF ya da HTML olarak kaydeder. PDF ve görseller kendi türünde kalır.
    func savePage() {
        guard canReadPage, let window = webView.window, window.attachedSheet == nil else { return }
        Task { @MainActor in
            guard let source = await PageSource.load(from: webView) else {
                notify("Couldn't save this page", icon: "exclamationmark.triangle")
                return
            }
            // Beklerken sekme değişmiş ya da başka bir pencere açılmış olabilir.
            guard webView.window === window, window.attachedSheet == nil else { return }
            let page = webView.committedURL
            let panel = NSSavePanel()
            // PDF ve görselin başlığı ölçülerini de yazar ("resim.png 80×40 pixels"); dosyanın kendi adı kullanılır.
            let name = source.isHTML ? cleanTitle : page?.deletingPathExtension().lastPathComponent ?? title
            panel.nameFieldStringValue = DownloadManager.safeFilename(name)
            panel.allowedContentTypes = source.isHTML ? [.webArchive, .pdf, .html] : [UTType(mimeType: source.type) ?? .data]
            panel.showsContentTypes = source.isHTML
            panel.isExtensionHidden = false
            panel.canCreateDirectories = true
            guard await panel.beginSheetModal(for: window) == .OK, let file = panel.url else { return }
            let type = source.isHTML ? panel.currentContentType ?? UTType(filenameExtension: file.pathExtension) : nil
            do {
                let data: Data? = switch type {
                case .some(.webArchive): await PageSource.archive(of: webView)
                case .some(.pdf): try await webView.pdf(configuration: WKPDFConfiguration())
                default: source.data
                }
                guard let data else { throw CocoaError(.fileWriteUnknown) }
                try await Task.detached(priority: .userInitiated) { try data.write(to: file, options: .atomic) }.value
                // İnternetten gelen bir dosyadır; gizli pencerede hangi siteden geldiği yazılmaz.
                DownloadManager.quarantine(file, source: isPrivate ? nil : page, page: isPrivate ? nil : page)
                notify("Page saved", icon: "arrow.down.circle", action: .reveal(file))
            } catch {
                notify("Couldn't save this page", icon: "exclamationmark.triangle")
            }
        }
    }

    /// Sayfanın kaynağı ayrı bir pencerede, düz metin olarak açılır.
    func showSource() {
        guard canReadPage else { return }
        Task { @MainActor in
            guard let source = await PageSource.load(from: webView), source.isText else {
                notify("This page has no source to show", icon: "exclamationmark.triangle")
                return
            }
            SourceWindows.shared.open(source, host: SiteIdentity.display(webView.committedURL) ?? title)
        }
    }
}
