import SwiftUI

/// Yerel yapay zekâ ile bugünün sekmelerini konuya göre gruplar ve adlandırır (Arc'taki Tidy Tabs gibi).
/// Yalnızca sekme başlıkları ve alan adları kullanılır; sayfa içeriği, sorgu dizeleri ve gizli sekmeler gönderilmez.
@MainActor
final class TabOrganizer: ObservableObject {
    static let shared = TabOrganizer()

    struct UndoState: Equatable {
        let id = UUID()
        let spaceID: UUID
        let groupCount: Int
        let usedAI: Bool
        let snapshot: BrowserStore.TodayLayoutSnapshot

        static func == (lhs: UndoState, rhs: UndoState) -> Bool { lhs.id == rhs.id }
    }

    struct UnavailablePrompt: Equatable {
        let id = UUID()
        let spaceID: UUID
        let message: String
    }

    @Published private(set) var isOrganizing = false
    @Published private(set) var organizingSpaceID: UUID?
    /// AI ile yeniden adlandırılan klasör ya da sekme grubunun kimliği.
    @Published private(set) var namingID: UUID?
    @Published private(set) var undoState: UndoState?
    @Published private(set) var unavailablePrompt: UnavailablePrompt?

    private var organizeTask: Task<Void, Never>?
    private var namingTask: Task<Void, Never>?
    private var undoTimer: Task<Void, Never>?

    /// Modelin seçebileceği sabit kategori anahtarları → SF Symbol eşlemesi.
    private static let categoryIcons: [String: String] = [
        "code": "chevron.left.forwardslash.chevron.right",
        "ai": "sparkles",
        "work": "briefcase",
        "docs": "doc.text",
        "shopping": "bag",
        "video": "play.rectangle",
        "music": "music.note",
        "news": "newspaper",
        "social": "bubble.left.and.bubble.right",
        "research": "magnifyingglass",
        "finance": "chart.line.uptrend.xyaxis",
        "travel": "airplane",
        "design": "paintpalette",
        "gaming": "gamecontroller",
        "general": "square.stack.3d.up",
    ]
    private static let categories = Array(categoryIcons.keys).sorted()

    private static let organizeSchema: AIStructuredSchema = .object(
        name: "TabGroups",
        properties: [
            .init(
                name: "groups",
                description: "Topic groups containing at least 2 related tab numbers each.",
                schema: .array(
                    .object(
                        name: "TabGroupItem",
                        properties: [
                            .init(name: "name", description: "Short English group name (1-3 words, Title Case, no emojis).", schema: .string),
                            .init(name: "category", description: "Best matching icon category for this group.", schema: .oneOf(name: "Category", values: categories)),
                            .init(name: "tabs", description: "List of 1-based tab numbers belonging to this group.", schema: .array(.integer)),
                        ]
                    )
                )
            ),
        ]
    )

    private static let namingSchema: AIStructuredSchema = .object(
        name: "GroupName",
        properties: [
            .init(name: "name", description: "Short English name summarizing these tabs (1-3 words, Title Case, no emojis).", schema: .string),
            .init(name: "category", description: "Best matching icon category for these tabs.", schema: .oneOf(name: "Category", values: categories)),
        ]
    )

    private static let organizeInstructions = """
    You organize open browser tabs into clean, meaningful topic groups.
    Rules:
    - Write every group name in natural English, 1 to 3 words, Title Case, without emojis or punctuation (e.g. "Software", "Shopping", "News", "Music and Video", "Swift Development", "Design").
    - Group tabs by topic, task, or purpose—not just by website when two different sites belong to the same topic.
    - Every group must contain at least 2 tabs. Do NOT create single-tab groups; simply omit standalone tabs so they stay ungrouped.
    - Use at most 6 groups. Merge closely related topics instead of creating too many tiny groups.
    - Each tab number can appear in at most one group. Use only the given 1-based tab numbers.
    """

    private static let namingInstructions = """
    You name a folder or group of browser tabs.
    Write a short, clear English name of 1 to 3 words in Title Case, without emojis or quotes (e.g. "Development", "Weekend Plans", "Reading List", "AI").
    Also choose the best matching icon category.
    """

    // MARK: - Sekmeleri düzenle

    func organize(in store: BrowserStore) {
        if isOrganizing {
            cancel()
            return
        }
        let spaceID = store.currentSpaceID
        let tabs = store.todayTabs.filter { !$0.isPrivate }
        guard tabs.count >= 2 else {
            store.showToast("You need at least 2 tabs to tidy", icon: "sparkles.rectangle.stack")
            return
        }

        dismissUnavailable()
        let snapshot = store.snapshotTodayLayout(for: spaceID)
        let summaries = tabs.enumerated().map { index, tab in
            TabSummary(index: index + 1, id: tab.id, title: tab.cleanTitle, host: Self.cleanHost(tab.displayURL), path: Self.safePath(tab.displayURL))
        }

        withAnimation(BrowserStore.snappy) {
            isOrganizing = true
            organizingSpaceID = spaceID
        }

        organizeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                withAnimation(BrowserStore.snappy) {
                    self.isOrganizing = false
                    self.organizingSpaceID = nil
                }
                self.organizeTask = nil
            }
            do {
                let client = try await AISettings.shared.makeClient()
                let maxTabs = client.pageBudget < 8_000 ? 40 : 90
                let selected = Array(summaries.prefix(maxTabs))
                let prompt = Self.organizePrompt(for: selected)
                let data = try await client.structured(
                    [AIMessage(role: .system, content: Self.organizeInstructions),
                     AIMessage(role: .user, content: prompt)],
                    schema: Self.organizeSchema
                )
                try Task.checkCancellation()

                let planned = Self.parseGroups(from: data, summaries: selected)
                guard !planned.isEmpty else {
                    store.showToast("No tabs share a topic", icon: "sparkles.rectangle.stack")
                    return
                }
                let created = store.applyOrganizedGroups(planned, in: spaceID)
                guard created > 0 else {
                    store.showToast("No tabs share a topic", icon: "sparkles.rectangle.stack")
                    return
                }
                self.presentUndo(UndoState(spaceID: spaceID, groupCount: created, usedAI: true, snapshot: snapshot))
            } catch is CancellationError {
                store.showToast("Tab tidying stopped", icon: "xmark.circle")
            } catch AIError.unavailable(let reason) {
                withAnimation(BrowserStore.spring) {
                    self.unavailablePrompt = UnavailablePrompt(spaceID: spaceID, message: reason)
                }
            } catch {
                store.showToast(error.localizedDescription, icon: "exclamationmark.triangle")
            }
        }
    }

    /// AI modeli kurulu/açık değilken kullanıcının isteğiyle çalışan hızlı site ve konu tabanlı gruplama.
    func organizeByDomain(in store: BrowserStore) {
        dismissUnavailable()
        let spaceID = store.currentSpaceID
        let tabs = store.todayTabs.filter { !$0.isPrivate }
        guard tabs.count >= 2 else {
            store.showToast("You need at least 2 tabs to tidy", icon: "square.stack.3d.up")
            return
        }
        let snapshot = store.snapshotTodayLayout(for: spaceID)
        let planned = Self.heuristicGroups(for: tabs)
        guard !planned.isEmpty else {
            store.showToast("No tabs share a site or topic", icon: "square.stack.3d.up")
            return
        }
        let created = store.applyOrganizedGroups(planned, in: spaceID)
        guard created > 0 else {
            store.showToast("No tabs share a site or topic", icon: "square.stack.3d.up")
            return
        }
        presentUndo(UndoState(spaceID: spaceID, groupCount: created, usedAI: false, snapshot: snapshot))
    }

    func cancel() {
        organizeTask?.cancel()
        organizeTask = nil
    }

    func undo(in store: BrowserStore) {
        guard let state = undoState else { return }
        undoTimer?.cancel()
        store.restoreTodayLayout(state.snapshot)
        withAnimation(BrowserStore.snappy) { undoState = nil }
        store.showToast("Tab tidy undone", icon: "arrow.uturn.backward")
    }

    func dismissUndo() {
        undoTimer?.cancel()
        withAnimation(BrowserStore.snappy) { undoState = nil }
    }

    func dismissUnavailable() {
        guard unavailablePrompt != nil else { return }
        withAnimation(BrowserStore.snappy) { unavailablePrompt = nil }
    }

    // MARK: - Klasör / grup adlandırma

    func renameGroup(_ group: TabGroup, in store: BrowserStore) {
        let tabs = store.tabs(in: group).filter { !$0.isPrivate }
        guard !tabs.isEmpty else { return }
        renameContainer(id: group.id, tabs: tabs, store: store) { name, icon in
            store.setGroupName(group.id, to: name, icon: icon)
        }
    }

    func renameFolder(_ folder: TabFolder, in store: BrowserStore) {
        let tabs = store.tabs(in: folder).filter { !$0.isPrivate }
        guard !tabs.isEmpty else {
            store.showToast("No tabs in the folder to name", icon: "folder")
            return
        }
        renameContainer(id: folder.id, tabs: tabs, store: store) { name, _ in
            store.setFolderName(folder.id, to: name)
        }
    }

    private func renameContainer(
        id: UUID,
        tabs: [BrowserTab],
        store: BrowserStore,
        apply: @escaping @MainActor (String, String) -> Void
    ) {
        namingTask?.cancel()
        let summaries = tabs.prefix(25).enumerated().map { index, tab in
            TabSummary(index: index + 1, id: tab.id, title: tab.cleanTitle, host: Self.cleanHost(tab.displayURL), path: Self.safePath(tab.displayURL))
        }
        withAnimation(BrowserStore.snappy) { namingID = id }

        namingTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.namingID == id {
                    withAnimation(BrowserStore.snappy) { self.namingID = nil }
                    self.namingTask = nil
                }
            }
            do {
                let client = try await AISettings.shared.makeClient()
                let prompt = "TABS:\n" + summaries.map(\.line).joined(separator: "\n") + "\n\nSuggest the best short English name:"
                let data = try await client.structured(
                    [AIMessage(role: .system, content: Self.namingInstructions),
                     AIMessage(role: .user, content: prompt)],
                    schema: Self.namingSchema
                )
                try Task.checkCancellation()
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rawName = json["name"] as? String else {
                    throw AIError.badResponse
                }
                let name = Self.sanitizeName(rawName)
                guard !name.isEmpty else { throw AIError.badResponse }
                let category = (json["category"] as? String)?.lowercased() ?? "general"
                let icon = Self.categoryIcons[category] ?? "square.stack.3d.up"
                apply(name, icon)
                store.showToast("Named “\(name)”", icon: "sparkles")
            } catch is CancellationError {
                return
            } catch {
                store.showToast(error.localizedDescription, icon: "exclamationmark.triangle")
            }
        }
    }

    // MARK: - Yardımcılar

    private func presentUndo(_ state: UndoState) {
        undoTimer?.cancel()
        withAnimation(BrowserStore.spring) { undoState = state }
        undoTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(14))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.undoState = nil }
        }
    }

    private struct TabSummary {
        let index: Int
        let id: UUID
        let title: String
        let host: String
        let path: String

        var line: String {
            let trimmedTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(72))
            if host.isEmpty { return "\(index). \(trimmedTitle)" }
            let location = path.isEmpty ? host : "\(host)/\(path)"
            return "\(index). [\(location)] \(trimmedTitle)"
        }
    }

    private static func organizePrompt(for summaries: [TabSummary]) -> String {
        let list = summaries.map(\.line).joined(separator: "\n")
        return "OPEN TABS (\(summaries.count)):\n\(list)\n\nGroup the related tabs in English:"
    }

    private static func cleanHost(_ url: URL?) -> String {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              var host = url.host()?.lowercased(), !host.isEmpty else { return "" }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Yalnızca sorgusuz, kimlik/token içermeyen en fazla 2 kısa yol parçası.
    private static func safePath(_ url: URL?) -> String {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return "" }
        let parts = url.pathComponents
            .filter { $0 != "/" && !$0.isEmpty && $0.count <= 24 }
            .prefix(2)
        return String(parts.joined(separator: "/").prefix(36))
    }

    private static func parseGroups(from data: Data, summaries: [TabSummary]) -> [(name: String, icon: String, tabIDs: [UUID])] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawGroups = root["groups"] as? [[String: Any]] else { return [] }

        let byIndex = Dictionary(uniqueKeysWithValues: summaries.map { ($0.index, $0.id) })
        var used = Set<UUID>()
        var mergedOrder: [String] = []
        var mergedByKey: [String: (name: String, icon: String, ids: [UUID])] = [:]

        for entry in rawGroups {
            let name = sanitizeName(entry["name"] as? String ?? "")
            guard !name.isEmpty else { continue }
            let category = (entry["category"] as? String)?.lowercased() ?? "general"
            let icon = categoryIcons[category] ?? "square.stack.3d.up"
            let indices = parseIntArray(entry["tabs"])
            let ids = indices.compactMap { index -> UUID? in
                guard let id = byIndex[index], !used.contains(id) else { return nil }
                used.insert(id)
                return id
            }
            guard !ids.isEmpty else { continue }

            let key = name.lowercased(with: Locale(identifier: "en"))
            if var existing = mergedByKey[key] {
                existing.ids.append(contentsOf: ids)
                mergedByKey[key] = existing
            } else {
                mergedOrder.append(key)
                mergedByKey[key] = (name: name, icon: icon, ids: ids)
            }
        }

        return mergedOrder.compactMap { key in
            guard let item = mergedByKey[key], item.ids.count >= 2 else { return nil }
            return (name: item.name, icon: item.icon, tabIDs: item.ids)
        }
    }

    private static func parseIntArray(_ raw: Any?) -> [Int] {
        guard let array = raw as? [Any] else { return [] }
        return array.compactMap { element in
            switch element {
            case let int as Int: int
            case let double as Double: Int(double)
            case let string as String: Int(string.trimmingCharacters(in: .whitespacesAndNewlines))
            default: nil
            }
        }
    }

    private static func sanitizeName(_ raw: String) -> String {
        let trimmed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”‘’•-*:#")))
        let collapsed = trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(28))
    }

    // MARK: - Site tabanlı yedek gruplayıcı

    private struct DomainRule {
        let name: String
        let icon: String
        let hosts: [String]
    }

    private static let domainRules: [DomainRule] = [
        DomainRule(name: "Software", icon: "chevron.left.forwardslash.chevron.right",
                   hosts: ["github.com", "gitlab.com", "stackoverflow.com", "developer.apple.com", "swift.org", "npmjs.com", "pypi.org", "docs.rs", "crates.io", "vercel.com", "localhost"]),
        DomainRule(name: "AI", icon: "sparkles",
                   hosts: ["chatgpt.com", "openai.com", "claude.ai", "anthropic.com", "gemini.google.com", "perplexity.ai", "huggingface.co", "ollama.com"]),
        DomainRule(name: "Music", icon: "music.note",
                   hosts: ["spotify.com", "music.apple.com", "music.youtube.com", "soundcloud.com"]),
        DomainRule(name: "Video", icon: "play.rectangle",
                   hosts: ["youtube.com", "youtu.be", "vimeo.com", "twitch.tv", "netflix.com", "primevideo.com", "disneyplus.com"]),
        DomainRule(name: "Shopping", icon: "bag",
                   hosts: ["trendyol.com", "hepsiburada.com", "amazon.com", "amazon.com.tr", "n11.com", "sahibinden.com", "ebay.com", "etsy.com"]),
        DomainRule(name: "Social", icon: "bubble.left.and.bubble.right",
                   hosts: ["x.com", "twitter.com", "reddit.com", "instagram.com", "linkedin.com", "facebook.com", "threads.net", "eksisozluk.com", "discord.com", "web.whatsapp.com", "slack.com"]),
        DomainRule(name: "Design", icon: "paintpalette",
                   hosts: ["figma.com", "dribbble.com", "behance.net", "canva.com", "unsplash.com", "pinterest.com"]),
        DomainRule(name: "Work and Docs", icon: "briefcase",
                   hosts: ["docs.google.com", "drive.google.com", "sheets.google.com", "mail.google.com", "calendar.google.com", "notion.so", "linear.app", "trello.com", "jira.com"]),
        DomainRule(name: "News", icon: "newspaper",
                   hosts: ["news.ycombinator.com", "news.google.com", "bbc.com", "nytimes.com", "theverge.com", "techcrunch.com", "webrazzi.com"]),
    ]

    private static func heuristicGroups(for tabs: [BrowserTab]) -> [(name: String, icon: String, tabIDs: [UUID])] {
        var buckets: [String: (name: String, icon: String, ids: [UUID])] = [:]
        var order: [String] = []
        var unmatched: [(tab: BrowserTab, host: String)] = []

        for tab in tabs {
            let host = cleanHost(tab.displayURL)
            guard !host.isEmpty else { continue }
            if let rule = domainRules.first(where: { r in r.hosts.contains { host == $0 || host.hasSuffix(".\($0)") } }) {
                if buckets[rule.name] == nil { order.append(rule.name) }
                var item = buckets[rule.name] ?? (rule.name, rule.icon, [])
                item.ids.append(tab.id)
                buckets[rule.name] = item
            } else {
                unmatched.append((tab, host))
            }
        }

        // Kurala girmeyen ama aynı siteden 2+ sekmesi olanları site adıyla grupla.
        let bySite = Dictionary(grouping: unmatched) { rootSite(of: $0.host) }
        for (site, entries) in bySite where entries.count >= 2 {
            let title = site.prefix(1).uppercased(with: Locale(identifier: "en")) + site.dropFirst()
            let key = "site:\(site)"
            order.append(key)
            buckets[key] = (name: title, icon: "globe", ids: entries.map(\.tab.id))
        }

        return order.compactMap { key in
            guard let item = buckets[key], item.ids.count >= 2 else { return nil }
            return (name: item.name, icon: item.icon, tabIDs: item.ids)
        }
    }

    private static func rootSite(of host: String) -> String {
        let parts = host.split(separator: ".")
        guard parts.count >= 2 else { return host }
        // ".com.tr", ".co.uk" gibi iki parçalı ülke uzantılarında 3. parçayı al.
        if parts.count >= 3, parts[parts.count - 1].count == 2, parts[parts.count - 2].count <= 3 {
            return String(parts[parts.count - 3])
        }
        return String(parts[parts.count - 2])
    }
}
