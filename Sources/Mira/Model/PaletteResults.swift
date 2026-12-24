import SwiftUI

/// Komut çubuğundaki bir satır.
struct PaletteItem: Identifiable {
    enum Kind {
        case navigate(URL)
        case tab(BrowserTab)
        case action(() -> Void)
    }

    let id: String
    let kind: Kind
    let title: String
    var subtitle: String? = nil
    var icon: String = "globe"
    var hint: String = "↵"
    /// Sekme (⇥) tuşuyla kutuya yazılacak metin (öneriler ve siteler için).
    var completion: String? = nil
    /// Başlıkta yazılan kısım normal, tamamlanan kısım kalın gösterilsin mi (Chrome gibi).
    var emphasizesCompletion = false
    /// Simge yerine sitenin favicon'u.
    var faviconURL: URL? = nil
    /// Komutu başka adlarla da bulmak için ("refresh" → Reload Page). Ekranda görünmez.
    var keywords = ""
    /// Bu satır vurgulanınca sayfa önceden yüklensin mi (yalnızca daha önce gidilmiş siteler).
    var preloads = false

    /// Satır yeniden çizilmeli mi: görünen her şey aynıysa hayır.
    func looksSame(as other: PaletteItem) -> Bool {
        id == other.id && title == other.title && subtitle == other.subtitle && icon == other.icon
            && hint == other.hint && faviconURL == other.faviconURL
    }
}

/// Komut çubuğunun hazır listesi. Satır yükseklikleri sabittir; her satırın yeri ve kartın boyu çizilmeden bilinir.
/// Eskiden boy çizimden sonra ölçülüyordu, bu yüzden kart içeriğinden önce açılıyordu.
struct PaletteContent {
    enum Line: Identifiable {
        case header(id: String, title: String)
        case row(index: Int, item: PaletteItem)

        /// Satırların kimliği içerikleri değil sıralarıdır: yazarken satırlar silinip yeniden yaratılmaz, yerinde güncellenir.
        var id: String {
            switch self {
            case .header(let id, _): "header-" + id
            case .row(let index, _): "row-\(index)"
            }
        }
    }

    static let rowHeight: CGFloat = 42
    static let headerHeight: CGFloat = 28
    static let inset: CGFloat = 8

    private(set) var lines: [Line] = []
    private(set) var items: [PaletteItem] = []
    /// Her satırın listedeki üst kenarı.
    private(set) var tops: [CGFloat] = []
    private(set) var height: CGFloat = 0
    private var sections: Set<String> = []
    private var ids: Set<String> = []

    var isEmpty: Bool { items.isEmpty }

    mutating func add(_ id: String, title: String? = nil, _ newItems: [PaletteItem]) {
        let fresh = newItems.filter { ids.insert($0.id).inserted }
        guard !fresh.isEmpty else { return }
        if height == 0 { height = Self.inset * 2 }
        if let title, sections.insert(id).inserted {
            lines.append(.header(id: id, title: title))
            height += Self.headerHeight
        }
        for item in fresh {
            lines.append(.row(index: items.count, item: item))
            tops.append(height - Self.inset * 2)
            items.append(item)
            height += Self.rowHeight
        }
    }

    /// Fare bu yükseklikteyken üstünde durduğu satır.
    func index(at y: CGFloat) -> Int? {
        tops.firstIndex { y >= $0 && y < $0 + Self.rowHeight }
    }
}

/// Yazılana göre komut çubuğunun sonuçlarını kurar. Her değişiklikte bir kez çalışır.
@MainActor
struct PaletteResults {
    let store: BrowserStore
    let text: String
    let suggestions: [String]
    /// Kutuda sekmenin değiştirilmemiş adresi mi duruyor (⌘L ilk açıldığında).
    let isCurrentAddress: Bool

    func build() -> PaletteContent {
        var content = PaletteContent()
        if text.isEmpty {
            addDefaults(to: &content)
        } else if isCurrentAddress {
            addCurrentPage(to: &content)
        } else {
            addMatches(to: &content)
        }
        return content
    }

    // MARK: - Boş kutu

    private func addDefaults(to content: inout PaletteContent) {
        let tabs = store.tabs
            .filter { ($0.spaceID == store.currentSpaceID || $0.isFavorite) && $0.id != store.selectedTab?.id }
            .sorted { $0.lastActive > $1.lastActive }
        content.add("tabs", title: "Recent Tabs", tabs.prefix(5).map(tabItem))
        if tabs.count < 3 {
            let open = openSites
            let sites = HistoryStore.shared.topSites(startingWith: "", limit: 8).filter { !open.contains($0.name) }
            content.add("sites", title: "Most Visited", sites.prefix(4).map { siteItem($0, emphasizes: false) })
        }
        let all = commands
        content.add("commands", title: "Commands", ["reopen", "private", "settings"].compactMap { id in all.first { $0.id == id } })
    }

    // MARK: - ⌘L ilk açılış

    private func addCurrentPage(to content: inout PaletteContent) {
        if let tab = store.selectedTab, let url = tab.displayURL {
            content.add("top", [PaletteItem(id: "reload-current", kind: .action { tab.reload() }, title: tab.title,
                                            subtitle: "Reload this page", icon: "arrow.clockwise", hint: "Reload ↵", faviconURL: url)])
        }
        let all = commands
        content.add("commands", ["copy", "share", "bookmark"].compactMap { id in all.first { $0.id == id } })
    }

    // MARK: - Yazarken

    private func addMatches(to content: inout PaletteContent) {
        content.add("top", answers)
        let shortcut = SiteShortcuts.match(text)
        if let shortcut {
            content.add("top", shortcutItems(shortcut.0, query: shortcut.1))
            // "wiki" tek başına yazıldıysa kelimenin kendisi de aranabilsin; boşlukla devam edince yalnızca site araması kalır.
            if !shortcut.1.isEmpty { return }
        }

        let isAddress = URLInput.isLikelyURL(text)
        var shown = Set(store.tabs.compactMap { $0.displayURL?.absoluteString })
        // Yazılan metin bilinen bir sitenin başıysa (ör. "you" → youtube.com) en üstte o site önerilir.
        if let site = topSite(isAddress: isAddress) {
            content.add("top", [siteItem(site, emphasizes: true)])
            shown.insert(site.url.absoluteString)
        }
        if isAddress {
            content.add("top", [PaletteItem(id: "go", kind: .navigate(URLInput.url(from: text)), title: text,
                                            subtitle: store.paletteEditsCurrentTab ? "Open in this tab" : "Go to site",
                                            icon: "arrow.up.right", hint: "Go ↵")])
        }
        content.add("top", [PaletteItem(id: "search", kind: .navigate(URLInput.searchURL(for: text)), title: text,
                                        subtitle: "Search with \(Preferences.shared.searchEngine.name)", icon: "magnifyingglass", hint: "Search ↵")])

        guard let needle = TextMatch.Needle(text) else { return }
        // Adıyla yazılan komut ("settings", "dark") arama önerilerinin üstünde durur.
        let found = matchingCommands(needle)
        let isNamed = found.first.map { $0.score >= 30 } == true && text.count >= 3
        if isNamed { content.add("commands", title: "Commands", found.prefix(3).map(\.item)) }

        // Arama önerileri arama satırının altında, başlıksız (Arc ve Chrome gibi).
        content.add(isNamed ? "suggestions" : "top", title: isNamed ? "Suggestions" : nil,
                    suggestions.prefix(isAddress || shortcut != nil || content.items.first?.id == "calc" ? 2 : 5).map { suggestion in
            PaletteItem(id: "suggestion-\(suggestion)", kind: .navigate(URLInput.searchURL(for: suggestion)),
                        title: suggestion, icon: "magnifyingglass", hint: "Search ↵", completion: suggestion, emphasizesCompletion: true)
        })

        content.add("tabs", title: "Switch to Tab", matchingTabs(needle))

        let marks = BookmarkStore.shared.bookmarks
            .compactMap { mark -> (Bookmark, Double)? in
                guard !shown.contains(mark.url.absoluteString) else { return nil }
                let title = mark.displayTitle + " " + (mark.folder ?? "")
                return TextMatch.score(needle, .init(title: title, url: mark.url)).map { (mark, $0) }
            }
            .sorted { $0.1 > $1.1 }
            .prefix(3)
            .map { mark, _ in
                PaletteItem(id: "bookmark-\(mark.id)", kind: .navigate(mark.url), title: mark.displayTitle,
                            subtitle: [mark.folder, mark.host].compactMap { $0 }.joined(separator: " · "),
                            icon: "bookmark", hint: "Go ↵", faviconURL: mark.url, preloads: true)
            }
        for case .navigate(let url) in marks.map(\.kind) { shown.insert(url.absoluteString) }
        content.add("bookmarks", title: "Bookmarks", Array(marks))

        let visits = HistoryStore.shared.search(text, limit: 12).filter { !shown.contains($0.id) }.prefix(3)
        content.add("history", title: "History", visits.map { entry in
            let site = TextMatch.site(entry.url)
            return PaletteItem(id: "history-\(entry.id)", kind: .navigate(entry.url), title: entry.title.isEmpty ? site : entry.title,
                               subtitle: site + (entry.url.path() == "/" ? "" : entry.url.path()), icon: "clock", hint: "Go ↵",
                               faviconURL: entry.url, preloads: true)
        })

        if content.items.count < 10 {
            let archived = store.archive.lazy.filter {
                !shown.contains($0.url.absoluteString) && TextMatch.score(needle, .init(title: $0.title, url: $0.url)) != nil
            }
            content.add("archive", title: "Archive", archived.prefix(2).map { entry in
                PaletteItem(id: "archive-\(entry.id)", kind: .action { store.restore(entry) }, title: entry.title,
                            subtitle: TextMatch.site(entry.url), icon: "archivebox", hint: "Reopen ↵")
            })
        }
        if !isNamed { content.add("commands", title: "Commands", found.prefix(3).map(\.item)) }
    }

    /// Hesap, birim dönüştürme ve dünya saati: yanıt en üstte, ↵ kopyalar.
    private var answers: [PaletteItem] {
        var items: [PaletteItem] = []
        if let value = QuickCalculator.evaluate(text) {
            let result = QuickCalculator.format(value)
            items.append(PaletteItem(id: "calc", kind: .action { copy(QuickCalculator.plain(value), shown: result, icon: "equal.circle") },
                                     title: "= \(result)", subtitle: "Copy result", icon: "equal.circle.fill", hint: "Copy ↵"))
        }
        if let conversion = UnitConverter.convert(text) {
            items.append(PaletteItem(id: "convert", kind: .action {
                copy(QuickCalculator.plain(conversion.value), shown: conversion.text, icon: "arrow.left.arrow.right")
            }, title: "= \(conversion.text)", subtitle: "\(conversion.source), copy result",
               icon: "arrow.left.arrow.right.circle.fill", hint: "Copy ↵"))
        }
        if let clock = WorldClock.lookup(text) {
            let shown = "\(clock.city) \(clock.time)"
            items.append(PaletteItem(id: "clock", kind: .action { copy(shown, shown: shown, icon: "clock") },
                                     title: "\(clock.city) · \(clock.time)", subtitle: clock.detail, icon: "clock.fill", hint: "Copy ↵"))
        }
        return items
    }

    private func copy(_ value: String, shown: String, icon: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        store.showToast("Copied \(shown)", icon: icon)
    }

    /// Site kısayolu: "yt kedi" doğrudan YouTube'da arar.
    private func shortcutItems(_ shortcut: SiteShortcuts.Shortcut, query: String) -> [PaletteItem] {
        let home = SiteShortcuts.url(for: shortcut, query: "")
        guard !query.isEmpty else {
            return [PaletteItem(id: "shortcut", kind: .navigate(home), title: "Search \(shortcut.name)",
                                subtitle: "Type what to search for, or press ↵ for the home page", hint: "⇥",
                                completion: shortcut.keyword, faviconURL: home)]
        }
        return [PaletteItem(id: "shortcut", kind: .navigate(SiteShortcuts.url(for: shortcut, query: query)), title: query,
                            subtitle: "Search \(shortcut.name)", hint: "Search ↵", faviconURL: home)]
            + suggestions.prefix(5).map { suggestion in
                PaletteItem(id: "shortcut-suggestion-\(suggestion)", kind: .navigate(SiteShortcuts.url(for: shortcut, query: suggestion)),
                            title: suggestion, subtitle: shortcut.name, icon: "magnifyingglass", hint: "Search ↵",
                            completion: "\(shortcut.keyword) \(suggestion)")
            }
    }

    // MARK: - Siteler ve sekmeler

    /// Geçmişte en çok girilen ve adı yazılanla başlayan site (Chrome'un satır içi tamamlaması gibi).
    private func topSite(isAddress: Bool) -> HistoryStore.Site? {
        var prefix = text.lowercased()
        if prefix.hasPrefix("www.") { prefix.removeFirst(4) }
        guard !prefix.isEmpty, !prefix.contains(" "), !prefix.contains("/"),
              let site = HistoryStore.shared.topSites(startingWith: prefix, limit: 1).first,
              site.name != prefix || !isAddress else { return nil }
        return site
    }

    private func siteItem(_ site: HistoryStore.Site, emphasizes: Bool) -> PaletteItem {
        PaletteItem(id: "site-\(site.name)", kind: .navigate(site.url), title: site.name, subtitle: site.title ?? "Go to site",
                    hint: "Go ↵", completion: site.name, emphasizesCompletion: emphasizes, faviconURL: site.url, preloads: emphasizes)
    }

    private var openSites: Set<String> { Set(store.tabs.compactMap { $0.displayURL.map(TextMatch.site) }) }

    private func matchingTabs(_ needle: TextMatch.Needle) -> [PaletteItem] {
        store.tabs
            .compactMap { tab -> (BrowserTab, Double)? in
                guard tab.id != store.selectedTab?.id else { return nil }
                // Yan yana yalnızca aynı alandaki sekmeler ve favoriler durabilir.
                if store.isChoosingSplitTab, !tab.isFavorite, tab.spaceID != store.currentSpaceID { return nil }
                return TextMatch.score(needle, .init(title: tab.title, url: tab.displayURL)).map { (tab, $0) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.lastActive > $1.0.lastActive }
            .prefix(3)
            .map { tabItem($0.0) }
    }

    private func tabItem(_ tab: BrowserTab) -> PaletteItem {
        let site = tab.displayURL.map(TextMatch.site) ?? ""
        return PaletteItem(id: tab.id.uuidString, kind: .tab(tab), title: tab.title, subtitle: site.isEmpty ? nil : site,
                           hint: store.isChoosingSplitTab ? "Open in split ↵" : "Switch to tab ↵")
    }

    // MARK: - Komutlar

    private func matchingCommands(_ needle: TextMatch.Needle) -> [(item: PaletteItem, score: Double)] {
        commands
            .compactMap { item -> (item: PaletteItem, score: Double)? in
                if let score = TextMatch.score(needle, .init(title: item.title, url: nil)) { return (item, score) }
                // Başka adıyla bulunan komut, adı doğrudan uyanların altında kalır.
                guard !item.keywords.isEmpty, needle.tokens.allSatisfy({ $0.count >= 3 }),
                      let score = TextMatch.score(needle, .init(title: "- " + item.keywords, url: nil)) else { return nil }
                return (item, score / 4)
            }
            .enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
    }

    /// Geçmişi silmek geri alınamaz; tek ↵ ile gitmesin.
    private static func confirmClearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear all browsing history?"
        alert.informativeText = "This removes every page you visited from this Mac. It can't be undone."
        alert.addButton(withTitle: "Clear History").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { HistoryStore.shared.clear() }
    }

    private var commands: [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(id: "new-space", kind: .action { store.addSpace() }, title: "Create New Space", icon: "square.stack.3d.up"),

            PaletteItem(id: "sidebar", kind: .action { store.toggleSidebar() },
                 title: store.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar",
                 icon: "sidebar.left", hint: "⌘S"),
        ]
        if let tab = store.selectedTab {
            items += [
                PaletteItem(id: "reload", kind: .action { tab.reload() }, title: "Reload Page", icon: "arrow.clockwise", hint: "⌘R", keywords: "refresh"),
                PaletteItem(id: "close-tab", kind: .action { store.close(tab) }, title: "Close Tab", icon: "xmark", hint: "⌘W"),
                PaletteItem(id: "duplicate", kind: .action { store.duplicate(tab) }, title: "Duplicate Tab", icon: "plus.square.on.square"),
                PaletteItem(id: "mute", kind: .action { tab.setMuted(!tab.isMuted) }, title: tab.isMuted ? "Unmute Tab" : "Mute Tab",
                     icon: tab.isMuted ? "speaker.wave.2" : "speaker.slash", hint: "⇧⌘M", keywords: "sound audio silence"),
                PaletteItem(id: "hard-reload", kind: .action { tab.reloadIgnoringCache() },
                     title: "Reload Without Cache", subtitle: "If the site keeps showing an old version", icon: "arrow.clockwise.circle", hint: "⌃⌘R"),
                PaletteItem(id: "print", kind: .action { tab.printPage() }, title: "Print / Save as PDF", icon: "printer", hint: "⌘P"),
                PaletteItem(id: "favorite", kind: .action { store.toggleFavorite(tab) },
                     title: tab.isFavorite ? "Remove from Favorites" : "Add to Favorites", icon: "star"),
                PaletteItem(id: "translate", kind: .action { store.toggleTranslation(tab) },
                     title: PageTranslator.shared.isActive(tab) ? "Show Original" : "Translate Page",
                     icon: "translate", hint: "⌥⌘T"),
                PaletteItem(id: "ai-summary", kind: .action {
                    AIAssistant.shared.show(.chat)
                    AIAssistant.shared.send("Summarize this page")
                }, title: "Summarize This Page", subtitle: "Mira AI, on this Mac", icon: "sparkles"),
                PaletteItem(id: "reader", kind: .action { store.toggleReader(tab) },
                     title: tab.reader == nil ? "Reader Mode" : "Exit Reader Mode", icon: "doc.plaintext", hint: "⇧⌘R"),
                PaletteItem(id: "read-aloud", kind: .action { ReadAloud.shared.toggle(tab) },
                     title: ReadAloud.shared.tabID == tab.id ? "Stop Reading Aloud" : "Read Page Aloud",
                     subtitle: "Reads the article or selected text, on this Mac", icon: "speaker.wave.2", hint: "⌥⌘R"),
                PaletteItem(id: "boost", kind: .action { store.toggleBoost(tab) },
                     title: "Boost: Customize This Site", subtitle: "Colors, fonts, hiding elements and CSS", icon: "paintbrush.pointed", hint: "⇧⌘B"),
                PaletteItem(id: "dark", kind: .action { store.toggleSiteDarkMode(tab) },
                     title: SiteStyles.shared.isDark(for: tab.displayURL?.host() ?? "") ? "Turn Off Dark Mode on This Site" : "Dark Mode on This Site",
                     icon: "moon", hint: "⌥⌘N"),
                PaletteItem(id: "zap", kind: .action { store.startZapping(tab) },
                     title: "Hide Element on Page", subtitle: "Remove ads and annoying boxes", icon: "eye.slash", hint: "⌥⌘X"),
                PaletteItem(id: "share", kind: .action { store.share(tab) },
                     title: "Share and QR Code", icon: "qrcode", hint: "⇧⌘U"),
                PaletteItem(id: "capture", kind: .action { store.captureScreenshot(of: tab) },
                     title: "Take Screenshot", subtitle: "Select an area, or capture the full page", icon: "camera.viewfinder", hint: "⇧⌘2"),
                PaletteItem(id: "save-page", kind: .action { tab.savePage() },
                     title: "Save Page As…", subtitle: "Web archive, PDF or HTML", icon: "square.and.arrow.down", hint: "⌥⌘S"),
                PaletteItem(id: "source", kind: .action { tab.showSource() },
                     title: "View Page Source", icon: "chevron.left.forwardslash.chevron.right", hint: "⌥⌘U"),
                PaletteItem(id: "inspector", kind: .action { store.openWebInspector(for: tab) },
                     title: "Web Inspector", icon: "hammer", hint: "⌥⌘I"),
                PaletteItem(id: "bookmark", kind: .action { store.toggleBookmark(tab) },
                     title: BookmarkStore.shared.isBookmarked(tab.displayURL) ? "Remove Bookmark" : "Add Bookmark",
                     icon: "bookmark", hint: "⌃⌘B"),
                PaletteItem(id: "pin", kind: .action { store.togglePin(tab) },
                     title: tab.isPinned ? "Unpin Tab" : "Pin Tab", icon: "pin", hint: "⌘D"),
                PaletteItem(id: "copy", kind: .action { store.copyLink(of: tab) },
                     title: "Copy Link", icon: "link", hint: "⇧⌘C"),
                PaletteItem(id: "copy-md", kind: .action { store.copyMarkdownLink(of: tab) },
                     title: "Copy as Markdown Link", icon: "text.badge.checkmark", hint: "⌥⇧⌘C"),
                PaletteItem(id: "reading-add", kind: .action { store.addToReadingList(tab) },
                     title: "Add to Reading List", subtitle: "Read later", icon: "eyeglasses", hint: "⌥⌘L"),
            ]
        }
        // Favorilerin adı kenar çubuğunda görünmez.
        if let tab = store.selectedTab, !tab.isFavorite {
            items.append(PaletteItem(id: "rename-tab", kind: .action { store.renameTab(tab) },
                              title: "Rename Tab", subtitle: "Keeps your name even when the page changes", icon: "pencil"))
        }
        items.append(PaletteItem(id: "side-panel", kind: .action { WebPanels.shared.toggle() },
                          title: "Notes and Web Panels", subtitle: "Notes, WhatsApp, Spotify… on the right edge",
                          icon: "sidebar.right", hint: "⌥⌘P"))
        if store.selectedTab?.displayURL != nil {
            items.append(PaletteItem(id: "panel-add", kind: .action { WebPanels.shared.addCurrentPage() },
                              title: "Add This Page as Web Panel", icon: "rectangle.righthalf.inset.filled"))
        }
        items.append(PaletteItem(id: "passwords", kind: .action { PasswordAutofill.openSettings() },
                          title: "Passwords", subtitle: "See saved passwords with Touch ID, import from Apple Passwords",
                          icon: "key.fill", hint: "⌥⌘K"))
        items.append(PaletteItem(id: "shortcuts", kind: .action { store.toggleShortcuts() },
                          title: "Keyboard Shortcuts", icon: "command", hint: "⌘/"))
        items.append(PaletteItem(id: "open-file", kind: .action { store.openFiles() },
                          title: "Open File…", subtitle: "Web pages, PDFs, images and text on this Mac", icon: "folder", hint: "⌘O"))
        items.append(PaletteItem(id: "downloads", kind: .action { store.showLibrary(.downloads) },
                          title: "Show Downloads", icon: "arrow.down.circle", hint: "⇧⌘J"))
        items.append(PaletteItem(id: "reading-list", kind: .action { store.showLibrary(.readingList) },
                          title: "Show Reading List", icon: "eyeglasses"))
        let duplicates = store.duplicateTabs.count
        if duplicates > 0 {
            items.append(PaletteItem(id: "close-duplicates", kind: .action { store.closeDuplicateTabs() },
                              title: "Close Duplicate Tabs",
                              subtitle: "\(duplicates) tabs show the same page; one of each is kept", icon: "square.on.square.dashed"))
        }
        if store.tabs.count > 1 {
            items.append(PaletteItem(id: "sleep-others", kind: .action { store.sleepOtherTabs() },
                              title: "Put Other Tabs to Sleep", subtitle: "Free memory; tabs reload when clicked", icon: "moon.zzz"))
        }
        if store.selectedTab != nil {
            items.append(PaletteItem(id: "find", kind: .action { store.showFind() }, title: "Find on Page", icon: "text.magnifyingglass", hint: "⌘F"))
            items.append(PaletteItem(id: "split", kind: .action { store.openSplitWithNewTab() },
                              title: "New Tab in Split View", icon: "rectangle.split.2x1", hint: "⌃⇧="))
        }
        if let tab = store.selectedTab, !tab.isPrivate, store.spaces.count > 1,
           ["http", "https"].contains(tab.displayURL?.scheme ?? ""),
           let site = Space.normalizedSite(tab.displayURL?.host() ?? "") {
            let routed = store.currentSpace.linkSites?.contains(site) == true
            items.append(PaletteItem(id: "route-site", kind: .action { store.toggleRoutingForCurrentSite() },
                              title: routed ? "Stop Opening \(site) in \(store.currentSpace.name)" : "Always Open \(site) in \(store.currentSpace.name)",
                              subtitle: "For links opened from other apps", icon: "arrow.triangle.branch"))
        }
        if store.split != nil {
            items.append(PaletteItem(id: "close-split", kind: .action { store.closeSplit() }, title: "Close Split View", icon: "rectangle"))
        }
        items.append(PaletteItem(id: "folder", kind: .action { store.createFolder() }, title: "New Folder", icon: "folder.badge.plus"))
        items.append(PaletteItem(id: "welcome", kind: .action { withAnimation(.easeOut(duration: 0.4)) { Preferences.shared.hasOnboarded = false } },
                          title: "Show Welcome Screen", subtitle: "Set up your space, bookmarks and default browser again", icon: "hand.wave"))
        items.append(PaletteItem(id: "import-arc", kind: .action { Task { await store.importFromArc() } },
                          title: "Import from Arc…", subtitle: "Spaces, folders, pinned tabs and favorites",
                          icon: "square.and.arrow.down.on.square"))
        items.append(PaletteItem(id: "get-extensions", kind: .action { SettingsOpener.shared.open(pane: "extensions") },
                          title: "Get Extensions…", subtitle: "Search, add and update extensions", icon: "puzzlepiece.extension"))
        items.append(PaletteItem(id: "extensions", kind: .action { ExtensionManager.shared.chooseAndInstall() },
                          title: "Load Extension from This Mac…", icon: "puzzlepiece.extension"))
        items.append(PaletteItem(id: "ai", kind: .action { AIAssistant.shared.show(.chat) },
                          title: "Chat with Mira AI", icon: "sparkles", hint: "⌘E"))
        items.append(PaletteItem(id: "agent", kind: .action { AIAssistant.shared.show(.agent) },
                          title: "Give Mira AI Agent a Task", icon: "cursorarrow.click.2", hint: "⇧⌘E"))
        if store.todayTabs.count >= 2 {
            items.append(PaletteItem(id: "ai-organize-tabs", kind: .action { TabOrganizer.shared.organize(in: store) },
                              title: "Tidy Tabs with AI",
                              subtitle: "Group and name today's tabs by topic, on this Mac",
                              icon: "sparkles.rectangle.stack", hint: "⌥⌘E"))
            items.append(PaletteItem(id: "domain-organize-tabs", kind: .action { TabOrganizer.shared.organizeByDomain(in: store) },
                              title: "Tidy Tabs by Site",
                              subtitle: "Group today's tabs by site and category",
                              icon: "square.stack.3d.up"))
        }
        if TabOrganizer.shared.undoState?.spaceID == store.currentSpaceID {
            items.append(PaletteItem(id: "undo-organize-tabs", kind: .action { TabOrganizer.shared.undo(in: store) },
                              title: "Undo Tab Tidy", icon: "arrow.uturn.backward"))
        }
        items.append(PaletteItem(id: "private", kind: .action { MiniWindows.shared.openPrivate(store: store) },
                          title: "New Private Window", icon: "eyeglasses", hint: "⇧⌘N"))
        items.append(PaletteItem(id: "history", kind: .action { store.showLibrary(.history) },
                          title: "Show History", icon: "clock", hint: "⌘Y"))
        items.append(PaletteItem(id: "bookmarks", kind: .action { store.showBookmarks() },
                          title: "Show Bookmarks", icon: "book", hint: "⌥⌘B"))
        items.append(PaletteItem(id: "library", kind: .action { store.toggleLibrary() },
                          title: "Library: Bookmarks, Downloads and Archive", icon: "books.vertical", hint: "⇧⌘L"))
        items.append(PaletteItem(id: "clear", kind: .action { store.clearTodayTabs() }, title: "Clear Today's Tabs", icon: "arrow.down.circle"))
        items.append(PaletteItem(id: "blocker", kind: .action { store.toggleBlocker() },
                          title: store.isBlockerEnabled ? "Turn Off Ad Blocker" : "Turn On Ad Blocker",
                          icon: "shield"))
        items.append(PaletteItem(id: "clear-history", kind: .action { Self.confirmClearHistory() }, title: "Clear History…", icon: "clock.arrow.circlepath"))
        if store.canReopenTab {
            items.append(PaletteItem(id: "reopen", kind: .action { store.reopenClosedTab() }, title: "Reopen Closed Tab",
                              subtitle: store.reopenSubtitle, icon: "arrow.uturn.backward", hint: "⇧⌘T", keywords: "undo restore"))
        }
        for space in store.spaces where space.id != store.currentSpaceID {
            items.append(PaletteItem(id: "space-\(space.id)", kind: .action { store.switchToSpace(space.id) },
                              title: "Go to Space: \(space.name)", icon: space.icon))
        }
        items.append(PaletteItem(id: "settings", kind: .action { SettingsOpener.shared.open() },
                          title: "Settings…", icon: "gearshape", hint: "⌘,", keywords: "preferences options"))
        for pane in SettingsPane.allCases {
            items.append(PaletteItem(id: "settings-\(pane.rawValue)", kind: .action { SettingsOpener.shared.open(pane: pane.rawValue) },
                              title: "Settings: \(pane.title)", icon: "gearshape", keywords: pane.settings.joined(separator: " ")))
        }
        for theme in SpaceTheme.all where theme.id != store.currentSpace.themeID {
            let spaceID = store.currentSpaceID
            items.append(PaletteItem(id: "theme-\(theme.id)", kind: .action { store.setTheme(theme.id, for: spaceID) },
                              title: "Theme: \(theme.name)", icon: "paintpalette"))
        }
        items += AppearanceMode.allCases.filter { $0 != Preferences.shared.appearance }.map { mode in
            PaletteItem(id: "appearance-\(mode.rawValue)", kind: .action { Preferences.shared.appearance = mode },
                 title: "Appearance: \(mode.name)", icon: mode.icon)
        }
        return items
    }
}
