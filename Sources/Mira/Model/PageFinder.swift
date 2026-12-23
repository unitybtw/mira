import WebKit

/// Sayfada bul sonucu: kaç eşleşme var ve hangisi seçili.
enum FindResult: Equatable {
    case notFound
    /// `position` 1'den başlar. WebKit sayıları vermiyorsa ikisi de nil.
    case found(position: Int?, count: Int?)
    /// Sayılamayacak kadar çok eşleşme var.
    case many

    var label: String? {
        switch self {
        case .notFound: "Not found"
        case .found(let position?, let count?): "\(position) of \(count)"
        case .found(_, let count?): "\(count)"
        case .found: nil
        case .many: "1000+"
        }
    }
}

/// Sayfada bul. WebKit'in açık arayüzü yalnızca "bulundu/bulunamadı" diyor; eşleşme sayısı ve sırası özel arayüzden
/// alınır. O arayüz yoksa açık olana dönülür, sayaç görünmez.
@MainActor
final class PageFinder: NSObject {
    private typealias FindFunction = @convention(c) (AnyObject, Selector, NSString, UInt, UInt) -> Void
    private static let findSelector = NSSelectorFromString("_findString:options:maxCount:")
    private static let delegateSelector = NSSelectorFromString("_setFindDelegate:")
    private static let hideSelector = NSSelectorFromString("_hideFindUI")
    private static let hasCounts = [findSelector, delegateSelector, hideSelector].allSatisfy(WKWebView.instancesRespond)
    /// Daha fazlasını saymak uzun sayfalarda yazmayı yavaşlatır.
    private static let limit = 1000

    /// WebKit'in `_WKFindOptions` değerleri.
    private enum Option {
        static let caseInsensitive: UInt = 1 << 0
        static let backwards: UInt = 1 << 3
        static let wrapAround: UInt = 1 << 4
        static let showsIndicator: UInt = 1 << 6
        static let determinesIndex: UInt = 1 << 9
    }

    /// Aranan metin ve sayfa. Yanıt başka bir arama ya da başka bir sayfa içinse yok sayılır.
    private var last: (text: String, url: URL?)?
    private var onResult: ((FindResult) -> Void)?

    /// `onResult` her yanıtta çağrılır: "sonraki"ye peş peşe basılınca WebKit her basışa sırayla yanıt verir,
    /// son yanıt kutunun gerçekten durduğu yerdir.
    func find(_ text: String, backwards: Bool, in webView: WKWebView, onResult: @escaping (FindResult) -> Void) async {
        guard Self.hasCounts else {
            onResult(await findWithoutCounts(text, backwards: backwards, in: webView))
            return
        }
        // WebKit sırayı yalnızca arama sayfanın başından başladıysa doğru sayar; metin değişince baştan başlanır.
        if last?.text != text || last?.url != webView.url {
            webView.perform(Self.hideSelector)
            _ = try? await webView.callAsyncJavaScript("getSelection()?.removeAllRanges()", contentWorld: .defaultClient)
            guard !Task.isCancelled else { return }
            last = (text, webView.url)
        }
        self.onResult = onResult
        webView.perform(Self.delegateSelector, with: self)
        var options = Option.caseInsensitive | Option.wrapAround | Option.showsIndicator | Option.determinesIndex
        if backwards { options |= Option.backwards }
        let function = unsafeBitCast(webView.method(for: Self.findSelector), to: FindFunction.self)
        function(webView, Self.findSelector, text as NSString, options, UInt(Self.limit))
    }

    /// Vurguyu ve seçimi kaldırır.
    func clear(in webView: WKWebView) {
        reset()
        if Self.hasCounts {
            webView.perform(Self.hideSelector)
            webView.evaluateJavaScript("getSelection()?.removeAllRanges()", in: nil, in: .defaultClient)
        } else {
            // Eşleşmeyen bir arama göstergeyi kapatır.
            webView.find("\u{2063}mira\u{2063}", configuration: WKFindConfiguration()) { _ in
                webView.evaluateJavaScript("getSelection()?.removeAllRanges()", in: nil, in: .defaultClient)
            }
        }
    }

    /// Sayfa değişti ya da kapandı: yoldaki yanıtlar yok sayılır, sayım baştan başlar.
    func reset() {
        last = nil
        onResult = nil
    }

    private func findWithoutCounts(_ text: String, backwards: Bool, in webView: WKWebView) async -> FindResult {
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.caseSensitive = false
        configuration.wraps = true
        return await withCheckedContinuation { continuation in
            webView.find(text, configuration: configuration) { result in
                continuation.resume(returning: result.matchFound ? .found(position: nil, count: nil) : .notFound)
            }
        }
    }

    // MARK: WebKit'in yanıtları

    @objc(_webView:didFindMatches:forString:withMatchIndex:)
    private func webView(_ webView: WKWebView, didFindMatches count: UInt, for text: String, index: Int) {
        guard last?.text == text else { return }
        // Sınırı aşan sayfada WebKit gerçek sayıyı vermez.
        guard count > 0, count <= UInt(Self.limit) else { onResult?(.many); return }
        onResult?(.found(position: (0..<Int(count)).contains(index) ? index + 1 : nil, count: Int(count)))
    }

    @objc(_webView:didFailToFindString:)
    private func webView(_ webView: WKWebView, didFailToFind text: String) {
        guard last?.text == text else { return }
        onResult?(.notFound)
    }
}
