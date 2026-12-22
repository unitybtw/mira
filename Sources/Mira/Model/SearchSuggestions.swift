import Foundation

/// Komut çubuğundaki arama önerileri: seçili arama motorunun öneri servisinden canlı gelir.
/// Yazdıkça istek atılır; önceki istek iptal edilir, sonuçlar kısa süre önbellekte tutulur.
@MainActor
final class SearchSuggestions: ObservableObject {
    static let shared = SearchSuggestions()

    /// Yalnızca sonuçlar yayınlanır; her harfte görünüm bir kez çizilsin.
    private(set) var query = ""
    @Published private(set) var results: [String] = []
    /// Bu yazı için yanıt bekleniyor mu (liste o sırada küçülüp yeniden büyümesin).
    private(set) var isLoading = false

    private var task: Task<Void, Never>?
    private var cache: [String: [String]] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "mira.searchSuggestions") as? Bool ?? true
    }

    /// Yazılan metin değişince çağrılır.
    func update(for text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text == query, isLoading { return }
        task?.cancel()
        query = text
        isLoading = false
        guard isEnabled, !text.isEmpty, text.count <= 120, !Self.looksPrivate(text) else {
            publish([])
            return
        }
        let engine = Preferences.shared.searchEngine
        let lower = text.lowercased()
        let key = engine.rawValue + "|" + lower
        if let cached = cache[key] {
            publish(cached)
            return
        }
        // Yeni sonuçlar gelene kadar hâlâ uyan eski öneriler ekranda kalır; liste titremez.
        publish(results.filter { $0.lowercased().hasPrefix(lower) && $0.lowercased() != lower })
        isLoading = true
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled, let self, let url = engine.suggestionURL(for: text) else { return }
            let fetched = await self.fetch(url)
            guard !Task.isCancelled, self.query == text else { return }
            self.isLoading = false
            guard let fetched else { return }
            let cleaned = Self.clean(fetched, query: text)
            if self.cache.count > 300 { self.cache.removeAll() }
            self.cache[key] = cleaned
            self.publish(cleaned)
        }
    }

    func reset() {
        task?.cancel()
        query = ""
        isLoading = false
        publish([])
    }

    private func publish(_ list: [String]) {
        if results != list { results = list }
    }

    /// Tam adresler, yerel sunucular ve IP adresleri arama motoruna gönderilmez.
    static func looksPrivate(_ text: String) -> Bool {
        if text.contains("://") || text.hasPrefix("/") { return true }
        guard !text.contains(" ") else { return false }
        let host = text.split(whereSeparator: { $0 == "/" || $0 == ":" }).first.map { $0.lowercased() } ?? ""
        if host == "localhost" || host.hasSuffix(".local") { return true }
        if text.contains("."), text.contains("/") || text.contains(":") || text.contains("@") { return true }
        let parts = host.split(separator: ".")
        return parts.count >= 3 && parts.allSatisfy { UInt8($0) != nil }
    }

    private func fetch(_ url: URL) async -> [String]? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        // Google bazen yerel kodlamayla (ISO-8859-9) yanıt verir; önce UTF-8, olmazsa Latin-5 denenir.
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1254) ?? ""
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return nil }
        // OpenSearch biçimi: ["sorgu", ["öneri1", "öneri2", …]]
        if let array = json as? [Any], array.count > 1, let list = array[1] as? [String] { return list }
        // DuckDuckGo'nun eski biçimi: [{"phrase": "…"}]
        if let list = json as? [[String: Any]] { return list.compactMap { $0["phrase"] as? String } }
        return nil
    }

    private static func clean(_ list: [String], query: String) -> [String] {
        var seen = Set<String>()
        return list
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("=") && $0.lowercased() != query.lowercased() && seen.insert($0.lowercased()).inserted }
            .prefix(6)
            .map { $0 }
    }
}

extension SearchEngine {
    /// Motorun öneri servisi (OpenSearch biçiminde yanıt verir).
    @MainActor
    func suggestionURL(for query: String) -> URL? {
        // Arayüzü İngilizce olup listesinde Türkçe de olanlara Türkçe öneriler gelir (çeviriyle aynı kural).
        let language = PageTranslator.defaultTarget.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier ?? "TR"
        var components: URLComponents?
        switch self {
        case .google:
            components = URLComponents(string: "https://suggestqueries.google.com/complete/search")
            components?.queryItems = [.init(name: "client", value: "firefox"), .init(name: "hl", value: language),
                                      .init(name: "gl", value: region.lowercased()),
                                      .init(name: "ie", value: "utf-8"), .init(name: "oe", value: "utf-8"), .init(name: "q", value: query)]
        case .duckDuckGo, .startpage:
            // Startpage'in öneri servisi yanıt vermiyor; aynı gizlilik anlayışındaki DuckDuckGo kullanılır.
            components = URLComponents(string: "https://duckduckgo.com/ac/")
            components?.queryItems = [.init(name: "type", value: "list"), .init(name: "kl", value: region.lowercased() + "-" + language),
                                      .init(name: "q", value: query)]
        case .bing:
            components = URLComponents(string: "https://api.bing.com/osjson.aspx")
            components?.queryItems = [.init(name: "query", value: query), .init(name: "mkt", value: language + "-" + region)]
        case .ecosia:
            components = URLComponents(string: "https://ac.ecosia.org/autocomplete")
            components?.queryItems = [.init(name: "type", value: "list"), .init(name: "q", value: query)]
        case .brave:
            components = URLComponents(string: "https://search.brave.com/api/suggest")
            components?.queryItems = [.init(name: "q", value: query)]
        }
        return components?.url
    }
}
