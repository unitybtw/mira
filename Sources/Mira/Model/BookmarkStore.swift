import AppKit
import Foundation
import UniformTypeIdentifiers

struct Bookmark: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var url: URL
    /// Klasör adı; nil ise klasörsüz.
    var folder: String?
    var added = Date()

    var host: String { SiteIdentity.display(url) ?? url.absoluteString }
    var displayTitle: String { title.isEmpty ? host : title }
}

/// Yer imleri: ~/Library/Application Support/Mira/bookmarks.json içinde tutulur.
/// Chrome'dan ve tüm tarayıcıların ortak HTML biçiminden içe aktarılır, HTML olarak dışa aktarılır.
@MainActor
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()

    @Published private(set) var bookmarks: [Bookmark] = []
    @Published private(set) var folders: [String] = []
    private var file: SavedFile

    private struct Saved: Codable {
        var bookmarks: [Bookmark]
        var folders: [String]
    }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        file = SavedFile(url: support.appendingPathComponent("bookmarks.json"))
        if let saved = file.load(Saved.self, recover: Self.recover) {
            bookmarks = saved.bookmarks
            folders = saved.folders
        }
    }

    /// Klasör listesi okunamıyorsa yer imlerinin klasörlerinden yeniden kurulur.
    private static func recover(from data: Data) -> Saved {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        var saved = Saved(bookmarks: SavedFile.records(Bookmark.self, in: data),
                          folders: (json?["folders"] as? [Any] ?? []).compactMap { $0 as? String })
        for folder in saved.bookmarks.compactMap(\.folder) where !saved.folders.contains(folder) { saved.folders.append(folder) }
        return saved
    }

    // MARK: - Sorgular

    func bookmark(for url: URL?) -> Bookmark? {
        guard let key = url.map(Self.key) else { return nil }
        return bookmarks.first { Self.key($0.url) == key }
    }

    func isBookmarked(_ url: URL?) -> Bool { bookmark(for: url) != nil }

    func items(in folder: String?) -> [Bookmark] {
        bookmarks.filter { $0.folder == folder }
    }

    func search(_ query: String, limit: Int) -> [Bookmark] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        return Array(bookmarks.filter {
            $0.title.localizedCaseInsensitiveContains(text) || $0.url.absoluteString.localizedCaseInsensitiveContains(text)
                || ($0.folder?.localizedCaseInsensitiveContains(text) ?? false)
        }.prefix(limit))
    }

    /// Adresler karşılaştırılırken sondaki "/" yok sayılır. "#..." ayrı bir sayfa olabilir (Gmail etiketleri), o yüzden kalır.
    /// Büyük/küçük harf yalnızca şema ve alan adında önemsizdir.
    static func key(_ url: URL) -> String {
        var text = url.absoluteString[...], fragment = ""
        if let hash = text.firstIndex(of: "#") {
            // Boş "#" yok sayılır.
            if text.index(after: hash) < text.endIndex { fragment = String(text[hash...]) }
            text = text[..<hash]
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let scheme = text.range(of: "://") else { return text + fragment }
        let end = text[scheme.upperBound...].firstIndex { $0 == "/" || $0 == "?" } ?? text.endIndex
        // Kullanıcı adı ve parola ("ad:parola@") olduğu gibi kalır.
        let host = text[scheme.upperBound..<end].lastIndex(of: "@").map { text.index(after: $0) } ?? scheme.upperBound
        return text[..<scheme.upperBound].lowercased() + text[scheme.upperBound..<host] + text[host..<end].lowercased()
            + text[end...] + fragment
    }

    // MARK: - Değişiklikler

    private static func cleanFolder(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    @discardableResult
    func add(title: String, url: URL, folder: String? = nil, atEnd: Bool = false) -> Bookmark? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else { return nil }
        if let existing = bookmark(for: url) { return existing }
        let clean = Self.cleanFolder(folder)
        let bookmark = Bookmark(title: title, url: url, folder: clean)
        if let clean, !folders.contains(clean) { folders.append(clean) }
        if atEnd { bookmarks.append(bookmark) } else { bookmarks.insert(bookmark, at: 0) }
        save()
        return bookmark
    }

    func remove(_ bookmark: Bookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
        save()
    }

    func rename(_ bookmark: Bookmark, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[index].title = title
        save()
    }

    func move(_ bookmark: Bookmark, to folder: String?) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        let clean = Self.cleanFolder(folder)
        if let clean, !folders.contains(clean) { folders.append(clean) }
        bookmarks[index].folder = clean
        save()
    }

    func addFolder(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !folders.contains(name) else { return }
        folders.append(name)
        save()
    }

    /// Klasörü siler; içindeki yer imleri klasörsüz kalır.
    func removeFolder(_ name: String) {
        folders.removeAll { $0 == name }
        for index in bookmarks.indices where bookmarks[index].folder == name { bookmarks[index].folder = nil }
        save()
    }

    func renameFolder(_ name: String, to newName: String) {
        let newName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != name, let index = folders.firstIndex(of: name) else { return }
        if folders.contains(newName) { folders.remove(at: index) } else { folders[index] = newName }
        for i in bookmarks.indices where bookmarks[i].folder == name { bookmarks[i].folder = newName }
        save()
    }

    private func save() {
        file.save(Saved(bookmarks: bookmarks, folders: folders))
    }

    // MARK: - İçe ve dışa aktarma

    /// Google Chrome (ve Brave, Edge, Arc gibi Chromium tarayıcıları) yer imlerinin bulunduğu dosyalar.
    static var chromiumSources: [(name: String, url: URL)] {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let candidates: [(String, String)] = [
            ("Google Chrome", "Google/Chrome/Default/Bookmarks"),
            ("Arc", "Arc/User Data/Default/Bookmarks"),
            ("Brave", "BraveSoftware/Brave-Browser/Default/Bookmarks"),
            ("Microsoft Edge", "Microsoft Edge/Default/Bookmarks"),
            ("Vivaldi", "Vivaldi/Default/Bookmarks"),
        ]
        return candidates.compactMap { name, path in
            let url = support.appendingPathComponent(path)
            return FileManager.default.fileExists(atPath: url.path) ? (name, url) : nil
        }
    }

    /// Chromium'un JSON yer imi dosyasını içe aktarır; kaç yer imi eklendiğini döndürür.
    func importChromium(from file: URL, source: String) -> Int {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else { return 0 }
        var seen = Set(bookmarks.map { Self.key($0.url) })
        var folderSet = Set(folders)
        var added = 0
        func walk(_ node: [String: Any], folder: String?) {
            if node["type"] as? String == "url" {
                if let text = node["url"] as? String, let url = URL(string: text),
                   let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) {
                    let k = Self.key(url)
                    if seen.insert(k).inserted {
                        let clean = Self.cleanFolder(folder)
                        if let clean, folderSet.insert(clean).inserted { folders.append(clean) }
                        bookmarks.append(Bookmark(title: node["name"] as? String ?? "", url: url, folder: clean))
                        added += 1
                    }
                }
            }
            for child in node["children"] as? [[String: Any]] ?? [] {
                let isFolder = child["type"] as? String == "folder"
                walk(child, folder: isFolder ? (child["name"] as? String).map { folderName(source, $0) } : folder)
            }
        }
        for key in ["bookmark_bar", "other", "synced"] {
            if let root = roots[key] as? [String: Any] { walk(root, folder: source) }
        }
        if added > 0 { save() }
        return added
    }

    /// İç içe klasörler tek seviyeye indirilir: "Chrome › İş".
    private func folderName(_ source: String, _ name: String) -> String { "\(source) › \(name)" }

    /// Safari, Firefox, Chrome'un "HTML olarak dışa aktar" dosyası (Netscape biçimi).
    func importHTML(from file: URL) -> Int {
        guard let html = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        var seen = Set(bookmarks.map { Self.key($0.url) })
        var folderSet = Set(folders)
        var added = 0
        var stack: [String] = []
        var pendingFolder: String?
        let scanner = Scanner(string: html)
        scanner.charactersToBeSkipped = nil
        while !scanner.isAtEnd {
            _ = scanner.scanUpToString("<")
            guard scanner.scanString("<") != nil, let tag = scanner.scanUpToString(">") else { break }
            _ = scanner.scanString(">")
            let lower = tag.lowercased()
            if lower.hasPrefix("h3") {
                pendingFolder = Self.decode(scanner.scanUpToString("</") ?? "")
            } else if lower.hasPrefix("dl") {
                if let pendingFolder { stack.append(pendingFolder) }
                pendingFolder = nil
            } else if lower.hasPrefix("/dl") {
                if !stack.isEmpty { stack.removeLast() }
            } else if lower.hasPrefix("a "), let href = Self.attribute("href", in: tag), let url = URL(string: href),
                      let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) {
                let title = Self.decode(scanner.scanUpToString("</") ?? "")
                let folder = Self.cleanFolder(stack.last.map { "Imported › \($0)" } ?? "Imported")
                let k = Self.key(url)
                if seen.insert(k).inserted {
                    if let folder, folderSet.insert(folder).inserted { folders.append(folder) }
                    bookmarks.append(Bookmark(title: title, url: url, folder: folder))
                    added += 1
                }
            }
        }
        if added > 0 { save() }
        return added
    }

    func exportHTML(to file: URL) throws {
        var lines = [
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
            "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
            "<TITLE>Bookmarks</TITLE>", "<H1>Mira Bookmarks</H1>", "<DL><p>",
        ]
        func entry(_ bookmark: Bookmark, indent: String) -> String {
            "\(indent)<DT><A HREF=\"\(Self.encode(bookmark.url.absoluteString))\" ADD_DATE=\"\(Int(bookmark.added.timeIntervalSince1970))\">\(Self.encode(bookmark.displayTitle))</A>"
        }
        for bookmark in items(in: nil) { lines.append(entry(bookmark, indent: "    ")) }
        for folder in folders {
            lines.append("    <DT><H3>\(Self.encode(folder))</H3>")
            lines.append("    <DL><p>")
            for bookmark in items(in: folder) { lines.append(entry(bookmark, indent: "        ")) }
            lines.append("    </DL><p>")
        }
        lines.append("</DL><p>")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let range = tag.range(of: name + "=\"", options: .caseInsensitive) else { return nil }
        let rest = tag[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return decode(String(rest[..<end]))
    }

    private static func encode(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
