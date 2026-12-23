import AppKit
import Foundation

struct HistoryEntry: Codable, Identifiable {
    var id: String { url.absoluteString }
    var url: URL
    var title: String
    var lastVisit: Date
    var visits: Int
}

/// Ziyaret geçmişi: ~/Library/Application Support/Mira/history.json içinde tutulur.
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    private var entries: [String: HistoryEntry] = [:]
    private var saveTask: Task<Void, Never>?
    private let maxEntries = 5000
    private var file: SavedFile

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let fileURL = support.appendingPathComponent("history.json")
        // Eski adla (Nova) tutulan geçmişi bir kez taşı.
        let legacy = support.deletingLastPathComponent().appendingPathComponent("Nova/history.json")
        if !FileManager.default.fileExists(atPath: fileURL.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: fileURL)
        }
        file = SavedFile(url: fileURL)
        if let saved = file.load([HistoryEntry].self, recover: { SavedFile.records(HistoryEntry.self, in: $0) }) {
            entries = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    func record(url: URL, title: String) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let key = url.absoluteString
        if var entry = entries[key] {
            entry.visits += 1
            entry.lastVisit = Date()
            if !title.isEmpty { entry.title = title }
            entries[key] = entry
        } else {
            entries[key] = HistoryEntry(url: url, title: title, lastVisit: Date(), visits: 1)
        }
        if let entry = entries[key] { updateIndex(entry) }
        if entries.count > maxEntries { trim() }
        objectWillChange.send()
        scheduleSave()
    }

    // MARK: - Arama

    private struct Indexed: Sendable {
        var entry: HistoryEntry
        let text: TextMatch.Folded
    }

    /// Aramaya hazır kayıtlar. Komut çubuğu açılırken arka planda hazırlanır, her ziyarette yalnızca o kayıt yenilenir.
    private var index: [Indexed]?
    private var indexPositions: [String: Int] = [:]
    private var indexTask: Task<Void, Never>?
    /// Arka planda hazırlanırken geçmiş değiştiyse eski sonuç kullanılmaz.
    private var generation = 0 { didSet { newestFirst = nil } }
    /// Geçmiş sayfası her çizimde binlerce kaydı yeniden sıralamasın.
    private var newestFirst: [HistoryEntry]?

    func prepareSearch() {
        guard index == nil, indexTask == nil else { return }
        let snapshot = Array(entries.values), started = generation
        indexTask = Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) { Self.makeIndex(snapshot) }.value
            guard let self else { return }
            self.indexTask = nil
            if self.index == nil, self.generation == started { self.adopt(built) }
        }
    }

    nonisolated private static func makeIndex(_ entries: [HistoryEntry]) -> [Indexed] {
        entries.map { Indexed(entry: $0, text: .init(title: $0.title, url: $0.url)) }
    }

    private func adopt(_ built: [Indexed]) {
        index = built
        indexPositions = Dictionary(uniqueKeysWithValues: built.enumerated().map { ($1.entry.id, $0) })
    }

    private func readyIndex() -> [Indexed] {
        if index == nil { adopt(Self.makeIndex(Array(entries.values))) }
        return index ?? []
    }

    private func updateIndex(_ entry: HistoryEntry) {
        generation += 1
        guard index != nil else { return }
        let indexed = Indexed(entry: entry, text: .init(title: entry.title, url: entry.url))
        if let position = indexPositions[entry.id] {
            index?[position] = indexed
        } else {
            indexPositions[entry.id] = index?.count
            index?.append(indexed)
        }
    }

    private func dropIndex() {
        generation += 1
        index = nil
        indexPositions = [:]
    }

    /// Sık ve yakın zamanda gidilenler öne çıkar.
    private static func frecency(_ entry: HistoryEntry, now: Date) -> Double {
        Double(min(entry.visits, 50)) * 1.5 + max(0, 30 - now.timeIntervalSince(entry.lastVisit) / 86_400)
    }

    /// Başlık ya da adreste geçen kayıtları uyum, sıklık ve yakınlığa göre sıralar.
    func search(_ query: String, limit: Int) -> [HistoryEntry] {
        guard let needle = TextMatch.Needle(query) else { return [] }
        let now = Date()
        var best: [(position: Int, score: Double)] = []
        let index = readyIndex()
        for position in index.indices {
            guard let match = TextMatch.score(needle, index[position].text) else { continue }
            let score = match + Self.frecency(index[position].entry, now: now)
            if best.count == limit, let last = best.last, score <= last.score { continue }
            best.insert((position, score), at: best.firstIndex { $0.score < score } ?? best.count)
            if best.count > limit { best.removeLast() }
        }
        return best.map { index[$0.position].entry }
    }

    struct Site {
        /// "youtube.com" ya da "localhost:3000".
        let name: String
        /// Sitenin ana sayfası; http ile gidilen siteler http kalır.
        let url: URL
        let title: String?
    }

    /// Adı verilen harflerle başlayan sitelerden en çok gidileni; boş metinde en çok gidilen siteler.
    func topSites(startingWith prefix: String, limit: Int) -> [Site] {
        let token = Array(prefix.utf8), now = Date()
        var totals: [[UInt8]: (score: Double, visits: Int, best: HistoryEntry, home: String?)] = [:]
        for item in readyIndex() where !item.text.host.isEmpty && item.text.host.starts(with: token) {
            let score = Self.frecency(item.entry, now: now)
            let isHome = ["", "/"].contains(item.entry.url.path()) && item.entry.url.query() == nil
            var total = totals[item.text.host] ?? (0, 0, item.entry, nil)
            total.score += score
            total.visits += item.entry.visits
            if item.entry.lastVisit > total.best.lastVisit { total.best = item.entry }
            if isHome, !item.entry.title.isEmpty { total.home = item.entry.title }
            totals[item.text.host] = total
        }
        // Tek harfte yalnızca gerçekten sık gidilen bir site önerilir.
        return totals.values
            .filter { token.count != 1 || $0.visits >= 8 }
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .compactMap { total in
                var parts = URLComponents()
                parts.scheme = total.best.url.scheme
                parts.host = total.best.url.host()
                parts.port = total.best.url.port
                parts.path = "/"
                return parts.url.map { Site(name: TextMatch.site($0), url: $0, title: total.home) }
            }
    }

    /// Kullanıcı geçmişi sildi: kapatılan sekmelerin bellekteki gezinme geçmişi de unutulur.
    /// Her şey silindiyse nil, yalnızca belli bir zamandan sonrası silindiyse o zaman verilir.
    var onErase: ((_ since: Date?) -> Void)?

    func clear() {
        onErase?(nil)
        file.removeAsideCopies()
        objectWillChange.send()
        entries.removeAll()
        dropIndex()
        saveNow()
    }

    /// Geçmiş sayfası için: en yeni ziyaret başta; metin verilirse başlıkta ya da adreste arar.
    func recent(matching query: String = "", limit: Int = 500) -> [HistoryEntry] {
        if newestFirst == nil { newestFirst = entries.values.sorted { $0.lastVisit > $1.lastVisit } }
        guard let needle = TextMatch.Needle(query) else { return Array((newestFirst ?? []).prefix(limit)) }
        let index = readyIndex()
        return Array((newestFirst ?? []).lazy.filter { entry in
            self.indexPositions[entry.id].map { TextMatch.score(needle, index[$0].text) != nil } ?? false
        }.prefix(limit))
    }

    var isEmpty: Bool { entries.isEmpty }

    func remove(_ entry: HistoryEntry) {
        objectWillChange.send()
        entries.removeValue(forKey: entry.id)
        dropIndex()
        saveNow()
    }

    /// Belli bir zamandan beri ziyaret edilenleri siler (son bir saat, bugün…).
    func remove(since date: Date) {
        onErase?(date)
        objectWillChange.send()
        entries = entries.filter { $0.value.lastVisit < date }
        dropIndex()
        saveNow()
    }

    /// Saklama süresi dolan kayıt sayısı; Ayarlar'da silmeden önce söylenir.
    func count(olderThan days: Int) -> Int {
        guard days > 0 else { return 0 }
        let limit = Date(timeIntervalSinceNow: -Double(days) * 86_400)
        return entries.values.count { $0.lastVisit < limit }
    }

    /// Ayarlardaki saklama süresinden eski ziyaretleri siler. Açılışta ve gün içinde düzenli olarak çağrılır.
    func removeExpired() {
        let days = Preferences.shared.keepsHistoryDays
        guard count(olderThan: days) > 0 else { return }
        let limit = Date(timeIntervalSinceNow: -Double(days) * 86_400)
        objectWillChange.send()
        entries = entries.filter { $0.value.lastVisit >= limit }
        file.removeAsideCopies()
        dropIndex()
        saveNow()
    }

    private func trim() {
        // Sınırda her ziyarette yeniden sıralamamak için biraz fazlası birden atılır.
        let keep = entries.values.sorted { $0.lastVisit > $1.lastVisit }.prefix(maxEntries - 200)
        entries = Dictionary(keep.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        dropIndex()
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        file.save(Array(entries.values))
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
    }
}
