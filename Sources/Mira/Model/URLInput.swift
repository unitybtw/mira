import Foundation

/// Adres çubuğuna yazılan metni bir URL'ye ya da arama sorgusuna çevirir.
enum URLInput {
    private static let knownSchemes: Set<String> = ["http", "https", "file", "about", "data"]

    static func isLikelyURL(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if fileURL(from: text) != nil { return true }
        guard !text.isEmpty, !text.contains(" "), !text.hasPrefix("/") else { return false }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), knownSchemes.contains(scheme) {
            if scheme == "http" || scheme == "https" {
                return !(url.host()?.isEmpty ?? true)
            }
            return text.count > scheme.count + 1
        }
        let authority = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        let host = stripPort(authority).lowercased()
        if host == "localhost" || isIPv4(host) { return true }
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."), !host.contains("..") else { return false }
        let labels = host.split(separator: ".")
        guard let tld = labels.last, tld.count >= 2, tld.allSatisfy(\.isLetter) else { return false }
        return true
    }

    @MainActor
    static func url(from raw: String) -> URL {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let file = fileURL(from: text) { return file }
        if isLikelyURL(text) {
            if let url = URL(string: text), let scheme = url.scheme?.lowercased(), knownSchemes.contains(scheme) {
                return url
            }
            let authority = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
            let host = stripPort(authority).lowercased()
            let scheme = isLocalHost(host) ? "http://" : "https://"
            if let url = URL(string: scheme + text) {
                return url
            }
        }
        return searchURL(for: text)
    }

    /// "/Users/…/sayfa.html" ya da "~/Desktop/not.pdf": bu Mac'te gerçekten olan bir dosyanın yolu.
    private static func fileURL(from text: String) -> URL? {
        guard text.count > 1, text.hasPrefix("/") || text.hasPrefix("~/") else { return nil }
        var isDirectory: ObjCBool = false
        let path = (text as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
        return URL(fileURLWithPath: path)
    }

    private static func stripPort(_ authority: String) -> String {
        guard let colon = authority.lastIndex(of: ":"),
              authority[authority.index(after: colon)...].allSatisfy(\.isNumber) else { return authority }
        return String(authority[..<colon])
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    /// Bu Mac'teki ya da yerel ağdaki aygıtlar; çoğunun şifreli sürümü yoktur.
    static func isLocalHost(_ raw: String) -> Bool {
        let host = raw.lowercased()
        if !host.contains(".") || host.hasSuffix(".local") || host.hasSuffix(".localhost") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 127 || parts[0] == 10
            || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    @MainActor
    static func searchURL(for query: String) -> URL {
        Preferences.shared.searchEngine.url(for: query)
    }
}
