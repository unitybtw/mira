import Foundation

/// Adres çubuğuna yazılan metni bir URL'ye ya da arama sorgusuna çevirir.
enum URLInput {
    private static let knownSchemes: Set<String> = ["http", "https", "file", "about", "data"]

    static func isLikelyURL(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return false }
        if let scheme = URL(string: text)?.scheme?.lowercased(), knownSchemes.contains(scheme) {
            return true
        }
        if text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1") { return true }
        let host = text.split(separator: "/").first.map(String.init) ?? text
        return host.contains(".") && !host.hasPrefix(".") && !host.hasSuffix(".")
    }

    @MainActor
    static func url(from raw: String) -> URL {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLikelyURL(text) {
            if let url = URL(string: text), let scheme = url.scheme?.lowercased(), knownSchemes.contains(scheme) {
                return url
            }
            let isLocal = text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1")
            if let url = URL(string: (isLocal ? "http://" : "https://") + text) {
                return url
            }
        }
        return searchURL(for: text)
    }

    @MainActor
    static func searchURL(for query: String) -> URL {
        Preferences.shared.searchEngine.url(for: query)
    }
}
