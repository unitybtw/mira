import Foundation

/// Kullanıcının kendi site arama kısayolu: "docs swift" → https://example.com/search?q=swift
struct CustomShortcut: Codable, Identifiable, Equatable {
    let keyword: String
    /// Aranan metnin yeri "%s" ile işaretlidir.
    let template: String

    var id: String { keyword }
    static let placeholder = "%s"

    var home: URL? {
        guard let parts = URLComponents(string: template.replacingOccurrences(of: Self.placeholder, with: "")) else { return nil }
        var home = URLComponents()
        home.scheme = parts.scheme
        home.host = parts.host
        home.port = parts.port
        home.path = "/"
        return home.url
    }

    var name: String {
        let host = home?.host() ?? template
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Yazılan metin adrese kaçışsız girmez; "&" ya da "#" adresin yapısını değiştiremez.
    func url(for query: String) -> URL? {
        guard !query.isEmpty else { return home }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#/%"))
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: template.replacingOccurrences(of: Self.placeholder, with: encoded))
    }

    enum Problem: String {
        case keyword = "Use one short word without spaces."
        case placeholder = "Put %s in the address where the search text goes."
        case address = "Enter a web address, such as example.com/search?q=%s."
    }

    static func make(keyword rawKeyword: String, address rawAddress: String) -> Result<CustomShortcut, InvalidShortcut> {
        let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (1...20).contains(keyword.count), !keyword.contains(where: \.isWhitespace) else { return .failure(.init(problem: .keyword)) }
        var address = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains(placeholder) else { return .failure(.init(problem: .placeholder)) }
        // Adresin içinde başka bir adres geçebilir: "web.archive.org/web/https://%s".
        if !address.contains("://") || !address.prefix(while: { $0 != "/" }).hasSuffix(":") { address = "https://" + address }
        let shortcut = CustomShortcut(keyword: keyword, template: address)
        // Aranan metin sitenin adını belirleyemez; yalnızca yolda ya da sorguda olabilir.
        guard let first = shortcut.url(for: "one"), let second = shortcut.url(for: "two"),
              ["http", "https"].contains(first.scheme?.lowercased() ?? ""),
              let host = first.host(), !host.isEmpty, host == second.host(), first.user() == nil, shortcut.home != nil else {
            return .failure(.init(problem: .address))
        }
        return .success(shortcut)
    }
}

struct InvalidShortcut: Error { let problem: CustomShortcut.Problem }

@MainActor
final class CustomShortcuts: ObservableObject {
    static let shared = CustomShortcuts()
    private static let key = "mira.searchShortcuts"

    @Published private(set) var all: [CustomShortcut]

    private init() {
        all = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([CustomShortcut].self, from: $0) } ?? []
    }

    /// Aynı kelimenin eski kısayolunun yerini alır.
    func add(_ shortcut: CustomShortcut) {
        all.removeAll { $0.keyword == shortcut.keyword }
        all.append(shortcut)
        all.sort { $0.keyword < $1.keyword }
        save()
    }

    func remove(_ shortcut: CustomShortcut) {
        all.removeAll { $0.keyword == shortcut.keyword }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
    }
}
