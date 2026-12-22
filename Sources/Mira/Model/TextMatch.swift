import Foundation

/// Komut çubuğunun arama eşleştirmesi. Büyük/küçük harf ve aksan ayrımı yapmaz ("istanbul" → "İstanbul"),
/// birden çok kelimede hepsini arar ("github mira"). Metinler bir kez sadeleştirilip bayt olarak saklanır;
/// böylece binlerce kayıt her harfte beklemeden taranır.
enum TextMatch {
    /// Aranacak yere göre sadeleştirilmiş kayıt.
    struct Folded: Sendable {
        let title: [UInt8]
        /// "www." olmadan, varsa bağlantı noktasıyla ("localhost:3000").
        let host: [UInt8]
        /// Alan adı ve yol; sorgu kısmı ("?utm=…") rastgele harflerle eşleştiği için dışarıda kalır.
        let address: [UInt8]

        init(title: String, url: URL?) {
            self.title = Array(TextMatch.fold(title).utf8)
            let host = url.map(TextMatch.site) ?? ""
            self.host = Array(host.utf8)
            address = Array((host + TextMatch.fold(url?.path() ?? "")).utf8.prefix(400))
        }
    }

    struct Needle {
        let tokens: [[UInt8]]

        init?(_ text: String) {
            tokens = TextMatch.fold(text).split(whereSeparator: \.isWhitespace).prefix(8).compactMap { word in
                var word = word
                for prefix in ["https://", "http://", "www."] where word.hasPrefix(prefix) { word = word.dropFirst(prefix.count) }
                if word.contains("/"), let query = word.firstIndex(where: { $0 == "?" || $0 == "#" }) { word = word[..<query] }
                return word.isEmpty ? nil : Array(word.utf8)
            }
            if tokens.isEmpty { return nil }
        }
    }

    static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// "https://www.youtube.com/x" → "youtube.com", "http://localhost:3000" → "localhost:3000".
    static func site(_ url: URL) -> String {
        var host = (url.host() ?? "").lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if let port = url.port { host += ":\(port)" }
        return host
    }

    /// Bütün kelimeler geçiyorsa ne kadar iyi uyduğu, yoksa nil. Kısa kelimeler yalnızca kelime başında aranır.
    static func score(_ needle: Needle, _ entry: Folded) -> Double? {
        var total = 0.0
        for token in needle.tokens {
            let best: Double
            if entry.host.starts(with: token) {
                best = 40
            } else if entry.title.starts(with: token) {
                best = 30
            } else if wordStart(of: token, in: entry.title) || wordStart(of: token, in: entry.host) {
                best = 22
            } else if token.count >= 3, contains(token, in: entry.title) || contains(token, in: entry.host) {
                best = 10
            } else if token.count >= 3, contains(token, in: entry.address) {
                best = 5
            } else {
                return nil
            }
            total += best
        }
        return total / Double(needle.tokens.count)
    }

    static func contains(_ token: [UInt8], in text: [UInt8]) -> Bool {
        guard token.count <= text.count else { return false }
        return text.withUnsafeBytes { hay in
            token.withUnsafeBytes { memmem(hay.baseAddress!, hay.count, $0.baseAddress!, $0.count) != nil }
        }
    }

    /// Metin içinde bir kelimenin başında geçiyor mu ("mira" → "Open Mira", ama "admiral" değil).
    static func wordStart(of token: [UInt8], in text: [UInt8]) -> Bool {
        guard token.count <= text.count, !token.isEmpty else { return false }
        return text.withUnsafeBytes { hay in
            token.withUnsafeBytes { needle in
                var start = 0
                while start + needle.count <= hay.count,
                      let hit = memmem(hay.baseAddress! + start, hay.count - start, needle.baseAddress!, needle.count) {
                    let offset = hay.baseAddress!.distance(to: UnsafeRawPointer(hit))
                    if offset == 0 || !isLetter(hay[offset - 1]) { return true }
                    start = offset + 1
                }
                return false
            }
        }
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (0x30...0x39).contains(byte) || (0x61...0x7A).contains(byte)
    }
}
