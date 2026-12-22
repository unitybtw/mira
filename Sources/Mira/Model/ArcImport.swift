import Foundation

/// Arc'ın kenar çubuğu dosyasını (StorableSidebar.json) okur: alanlar, klasörler, sabit sekmeler ve favoriler.
///
/// Dosyanın biçimi belgelenmemiş; bu yüzden her alan isteğe bağlı sayılır ve tanınmayan öğeler atlanır.
/// Yalnızca okunur, Arc'ın dosyasına hiçbir şey yazılmaz. Çerez, parola ve geçmiş alınmaz.
struct ArcImport: Equatable {
    struct Tab: Equatable {
        var title: String
        var url: URL
        /// Bulunduğu klasör; iç içe klasörler tek seviyeye indirilir: "İş › Raporlar".
        var folder: String?
    }

    struct Space: Equatable {
        var name: String
        var emoji: String?
        /// Arc'ın kendi simge adı ("star", "briefcase"…).
        var iconName: String?
        /// Alan renginin "RRGGBB" karşılığı.
        var colorHex: String?
        /// Boş klasörler alınmaz; sıra Arc'taki gibidir.
        var folders: [String]
        var tabs: [Tab]
    }

    var spaces: [Space]
    var favorites: [Tab]

    static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Arc/StorableSidebar.json")
    }

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: defaultFile.path) }

    /// Dosya Arc'ın kenar çubuğu değilse nil.
    init?(data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sidebar = root["sidebar"] as? [String: Any],
              let containers = sidebar["containers"] as? [Any],
              let main = containers.lazy.compactMap({ $0 as? [String: Any] })
                  .first(where: { $0["spaces"] is [Any] && $0["items"] is [Any] }) else { return nil }

        let tree = Tree(items: main["items"] as? [Any] ?? [])

        var spaces: [Space] = []
        // Listeler "kimlik, nesne, kimlik, nesne…" diye dizilir; yalnızca nesneler gerekli.
        for case let raw as [String: Any] in main["spaces"] as? [Any] ?? [] {
            let title = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let info = raw["customInfo"] as? [String: Any]
            let icon = info?["iconType"] as? [String: Any]
            var folders: [String] = []
            var tabs: [Tab] = []
            if let pinned = Self.pinnedContainer(of: raw) { tree.collect(pinned, folder: nil, folders: &folders, tabs: &tabs) }
            let used = Set(tabs.compactMap(\.folder))
            spaces.append(Space(
                name: title.isEmpty ? "Space \(spaces.count + 1)" : title,
                emoji: icon?["emoji_v2"] as? String,
                iconName: icon?["icon"] as? String,
                colorHex: Self.color(in: info?["windowTheme"] as? [String: Any]),
                folders: folders.filter(used.contains),
                tabs: tabs
            ))
        }

        // Favoriler: Arc'ta profil başına bir liste; Mira'da favoriler ortak olduğundan birleştirilir.
        var favorites: [Tab] = []
        var ignored: [String] = []
        for case let id as String in main["topAppsContainerIDs"] as? [Any] ?? [] {
            tree.collect(id, folder: nil, folders: &ignored, tabs: &favorites)
        }
        var seen = Set<URL>()
        favorites = favorites.filter { seen.insert($0.url).inserted }.map { Tab(title: $0.title, url: $0.url, folder: nil) }

        self.spaces = spaces
        self.favorites = favorites
    }

    /// Sabit sekmelerin kabı: yeni biçimde [{"pinned": {}}, "kimlik", …], eskisinde ["pinned", "kimlik", …].
    private static func pinnedContainer(of space: [String: Any]) -> String? {
        for key in ["newContainerIDs", "containerIDs"] {
            guard let list = space[key] as? [Any] else { continue }
            for (index, entry) in list.enumerated() where index + 1 < list.count {
                let isPinned = (entry as? [String: Any])?["pinned"] != nil || entry as? String == "pinned"
                if isPinned, let id = list[index + 1] as? String { return id }
            }
        }
        return nil
    }

    private static func color(in theme: [String: Any]?) -> String? {
        guard let palette = theme?["primaryColorPalette"] as? [String: Any],
              let tone = (palette["midTone"] ?? palette["shaded"] ?? palette["tinted"]) as? [String: Any],
              let red = tone["red"] as? Double, let green = tone["green"] as? Double, let blue = tone["blue"] as? Double,
              red.isFinite, green.isFinite, blue.isFinite else { return nil }
        // Geniş renk uzayında değerler 0…1 dışına taşabilir.
        let parts = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    /// Düz öğe listesinden kurulan ağaç.
    private struct Tree {
        private var items: [String: [String: Any]] = [:]
        private var children: [String: [String]] = [:]

        init(items list: [Any]) {
            for case let item as [String: Any] in list {
                guard let id = item["id"] as? String else { continue }
                items[id] = item
                if let parent = item["parentID"] as? String { children[parent, default: []].append(id) }
            }
        }

        /// Sıra üst öğenin childrenIds listesinden gelir; listede olmayanlar sona eklenir.
        private func orderedChildren(of id: String) -> [String] {
            let known = children[id] ?? []
            let listed = (items[id]?["childrenIds"] as? [Any] ?? []).compactMap { $0 as? String }.filter { items[$0] != nil }
            let listedSet = Set(listed)
            return listed + known.filter { !listedSet.contains($0) }
        }

        func collect(_ id: String, folder: String?, folders: inout [String], tabs: inout [Tab]) {
            var visited: Set<String> = [id]
            collect(id, folder: folder, folders: &folders, tabs: &tabs, visited: &visited)
        }

        /// `visited`: bozuk bir dosyada öğeler birbirini gösterirse sonsuz döngüye girilmez.
        private func collect(_ id: String, folder: String?, folders: inout [String], tabs: inout [Tab], visited: inout Set<String>) {
            for child in orderedChildren(of: id) where visited.insert(child).inserted {
                guard let item = items[child], let data = item["data"] as? [String: Any] else { continue }
                let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let tab = data["tab"] as? [String: Any] {
                    guard let text = tab["savedURL"] as? String, let url = URL(string: text),
                          let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                          url.host()?.isEmpty == false else { continue }
                    let name = title.isEmpty ? (tab["savedTitle"] as? String ?? "") : title
                    tabs.append(Tab(title: name.isEmpty ? (url.host() ?? text) : name, url: url, folder: folder))
                } else if data["list"] != nil {
                    let own = title.isEmpty ? "Folder" : title
                    let path = folder.map { "\($0) › \(own)" } ?? own
                    if !folders.contains(path) { folders.append(path) }
                    collect(child, folder: path, folders: &folders, tabs: &tabs, visited: &visited)
                } else {
                    // Bölünmüş görünüm gibi sarmalayıcılar: içindeki sekmeler aynı yere alınır.
                    collect(child, folder: folder, folders: &folders, tabs: &tabs, visited: &visited)
                }
            }
        }
    }
}
