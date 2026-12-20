import Foundation

/// Safari'deki Okuma Listesi: daha sonra okunacak sayfalar.
/// ~/Library/Application Support/Mira/reading-list.json içinde tutulur.
struct ReadingItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    var excerpt: String
    var minutes: Int?
    var added = Date()
    var isRead = false

    var host: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

@MainActor
final class ReadingList: ObservableObject {
    static let shared = ReadingList()

    @Published private(set) var items: [ReadingItem] = []
    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("reading-list.json")
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode([ReadingItem].self, from: data) {
            items = saved
        }
    }

    var unreadCount: Int { items.filter { !$0.isRead }.count }

    func contains(_ url: URL?) -> Bool {
        guard let url else { return false }
        return items.contains { Self.same($0.url, url) }
    }

    /// Ekler; zaten listedeyse okunmamış yapıp en üste taşır. Eklendiyse true döner.
    @discardableResult
    func add(url: URL, title: String, excerpt: String, minutes: Int?) -> Bool {
        if let index = items.firstIndex(where: { Self.same($0.url, url) }) {
            var item = items.remove(at: index)
            item.isRead = false
            item.added = Date()
            items.insert(item, at: 0)
            save()
            return false
        }
        items.insert(ReadingItem(url: url, title: title, excerpt: excerpt, minutes: minutes), at: 0)
        save()
        return true
    }

    func setRead(_ item: ReadingItem, _ isRead: Bool) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isRead = isRead
        save()
    }

    /// Okuma listesindeki bir sayfa açıldıysa okunmuş sayılır.
    func markRead(url: URL?) {
        guard let url, let index = items.firstIndex(where: { Self.same($0.url, url) && !$0.isRead }) else { return }
        items[index].isRead = true
        save()
    }

    func remove(_ item: ReadingItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearRead() {
        items.removeAll(where: \.isRead)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func same(_ a: URL, _ b: URL) -> Bool {
        func normalized(_ url: URL) -> String {
            var string = url.absoluteString
            if let hash = string.firstIndex(of: "#") { string = String(string[..<hash]) }
            if string.hasSuffix("/") { string.removeLast() }
            return string.replacingOccurrences(of: "://www.", with: "://")
        }
        return normalized(a) == normalized(b)
    }
}
