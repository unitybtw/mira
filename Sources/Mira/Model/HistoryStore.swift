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
    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("history.json")
        // Eski adla (Nova) tutulan geçmişi bir kez taşı.
        let legacy = support.deletingLastPathComponent().appendingPathComponent("Nova/history.json")
        if !FileManager.default.fileExists(atPath: fileURL.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: fileURL)
        }
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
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
        if entries.count > maxEntries { trim() }
        objectWillChange.send()
        scheduleSave()
    }

    /// Başlık ya da adreste geçen kayıtları sık ve yakın ziyarete göre sıralar.
    func search(_ query: String, limit: Int) -> [HistoryEntry] {
        let text = query.lowercased()
        guard !text.isEmpty else { return [] }
        let now = Date()
        return entries.values
            .compactMap { entry -> (HistoryEntry, Double)? in
                let host = entry.url.host()?.lowercased().replacingOccurrences(of: "www.", with: "") ?? ""
                let inHost = host.hasPrefix(text)
                guard inHost
                    || entry.title.lowercased().contains(text)
                    || entry.url.absoluteString.lowercased().contains(text) else { return nil }
                let days = now.timeIntervalSince(entry.lastVisit) / 86_400
                let score = Double(min(entry.visits, 50)) * 2 + max(0, 30 - days) + (inHost ? 40 : 0)
                return (entry, score)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    func clear() {
        objectWillChange.send()
        entries.removeAll()
        saveNow()
    }

    /// Geçmiş sayfası için: en yeni ziyaret başta; metin verilirse başlıkta ya da adreste arar.
    func recent(matching query: String = "", limit: Int = 500) -> [HistoryEntry] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return Array(entries.values
            .filter { text.isEmpty || $0.title.localizedCaseInsensitiveContains(text) || $0.url.absoluteString.localizedCaseInsensitiveContains(text) }
            .sorted { $0.lastVisit > $1.lastVisit }
            .prefix(limit))
    }

    func remove(_ entry: HistoryEntry) {
        objectWillChange.send()
        entries.removeValue(forKey: entry.id)
        saveNow()
    }

    /// Belli bir zamandan beri ziyaret edilenleri siler (son bir saat, bugün…).
    func remove(since date: Date) {
        objectWillChange.send()
        entries = entries.filter { $0.value.lastVisit < date }
        saveNow()
    }

    private func trim() {
        let keep = entries.values.sorted { $0.lastVisit > $1.lastVisit }.prefix(maxEntries)
        entries = Dictionary(keep.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        let data = try? JSONEncoder().encode(Array(entries.values))
        try? data?.write(to: fileURL, options: .atomic)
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
