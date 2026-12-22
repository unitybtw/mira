import SwiftUI

/// Arc'taki Komut Çubuğu: adres, arama, açık sekmeler ve eylemler tek kutuda.
struct CommandPalette: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var suggestions = SearchSuggestions.shared
    @ViewState private var query = ""
    @ViewState private var highlighted = 0
    /// Klavyeyle gezinince artar; liste yalnızca o zaman kaydırılır.
    @ViewState private var keyboardMoves = 0
    /// Son klavye hareketindeki imleç yeri: liste duran farenin altından kayınca vurgu fareye kaçmasın.
    @ViewState private var parkedMouse: CGPoint?
    /// Boş kutuda ↓ ile açık sekmeler ve komutlar gösterilir; yoksa yalnızca küçük arama hapı.
    @ViewState private var showsDefaults = false
    @FocusState private var isFocused: Bool

    /// Arc gibi: boşken dar bir hap, yazınca genişleyip sonuçları açan kart.
    private var isExpanded: Bool { !text.isEmpty || showsDefaults }
    /// Liste yüksekliği: hızlı ama sekmeyen yay.
    static let heightSpring = Animation.spring(response: 0.3, dampingFraction: 0.9)
    static let highlightSpring = Animation.spring(response: 0.22, dampingFraction: 0.9)
    @ViewState private var listHeight: CGFloat = 0
    @Namespace private var highlight

    private struct Item: Identifiable {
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
    }

    private struct Section: Identifiable {
        let id: String
        let title: String?
        let items: [Item]
    }

    // MARK: - İçerik

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Sonuçlar yalnızca yazı, öneriler ya da ↓ değişince bir kez hesaplanır ve saklanır.
    /// Eskiden her çizimde (fare satırdan satıra geçince, yükseklik ölçülünce…) birkaç kez yeniden
    /// hesaplanıyordu; takılmanın asıl nedeni buydu.
    @ViewState private var cachedSections: [Section] = []
    @ViewState private var cachedIcon = "magnifyingglass"

    private func refresh() {
        cachedSections = isExpanded ? buildSections() : []
        cachedIcon = computeIcon()
        if highlighted >= cachedSections.reduce(0, { $0 + $1.items.count }) {
            highlighted = query.isEmpty ? -1 : 0
        }
    }

    private func buildSections() -> [Section] {
        let text = self.text
        var result: [Section] = []

        if !text.isEmpty {
            var top: [Item] = []
            let engine = Preferences.shared.searchEngine.name
            // Hesap makinesi: "12*(3+4)" yazınca sonuç en üstte (Chrome ve Arc gibi).
            if let value = QuickCalculator.evaluate(text) {
                let result = QuickCalculator.format(value)
                top.append(Item(id: "calc", kind: .action {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(QuickCalculator.plain(value), forType: .string)
                    store.showToast("Copied \(result)", icon: "equal.circle")
                }, title: "= \(result)", subtitle: "Copy result", icon: "equal.circle.fill", hint: "Copy ↵"))
            }
            if let conversion = UnitConverter.convert(text) {
                top.append(Item(id: "convert", kind: .action {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(QuickCalculator.plain(conversion.value), forType: .string)
                    store.showToast("Copied \(conversion.text)", icon: "arrow.left.arrow.right")
                }, title: "= \(conversion.text)", subtitle: "\(conversion.source), copy result",
                   icon: "arrow.left.arrow.right.circle.fill", hint: "Copy ↵"))
            }
            if let clock = WorldClock.lookup(text) {
                top.append(Item(id: "clock", kind: .action {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\(clock.city) \(clock.time)", forType: .string)
                    store.showToast("Copied \(clock.city) \(clock.time)", icon: "clock")
                }, title: "\(clock.city) · \(clock.time)", subtitle: clock.detail, icon: "clock.fill", hint: "Copy ↵"))
            }
            // Site kısayolu: "yt kedi" doğrudan YouTube'da arar.
            if let (shortcut, rest) = SiteShortcuts.match(text) {
                let home = SiteShortcuts.url(for: shortcut, query: "")
                if rest.isEmpty {
                    top.append(Item(id: "shortcut", kind: .navigate(home), title: "Search \(shortcut.name)",
                                    subtitle: "Type what to search for, or press ↵ for the home page", hint: "⇥",
                                    completion: shortcut.keyword, faviconURL: home))
                } else {
                    top.append(Item(id: "shortcut", kind: .navigate(SiteShortcuts.url(for: shortcut, query: rest)), title: rest,
                                    subtitle: "Search \(shortcut.name)", hint: "Search ↵", faviconURL: home))
                }
                for (index, suggestion) in suggestions.results.prefix(5).enumerated() where !rest.isEmpty {
                    top.append(Item(id: "shortcut-suggestion-\(index)-\(suggestion)",
                                    kind: .navigate(SiteShortcuts.url(for: shortcut, query: suggestion)),
                                    title: suggestion, subtitle: shortcut.name, icon: "magnifyingglass", hint: "Search ↵",
                                    completion: "\(shortcut.keyword) \(suggestion)", emphasizesCompletion: false))
                }
                // "wiki" tek başına yazıldıysa kelimenin kendisi de aranabilsin; boşlukla devam edince yalnızca site araması kalır.
                if !rest.isEmpty {
                    result.append(Section(id: "top", title: nil, items: top))
                    return result
                }
            }
            // Yazılan metin bilinen bir sitenin başıysa (ör. "you" → youtube.com) en üstte o site önerilir.
            if let site = topSite(for: text) {
                top.append(site)
            }
            if URLInput.isLikelyURL(text) {
                top.append(Item(id: "go", kind: .navigate(URLInput.url(from: text)), title: text,
                                subtitle: store.paletteEditsCurrentTab ? "Open in this tab" : "Go to site",
                                icon: "arrow.up.right"))
            }
            top.append(Item(id: "search", kind: .navigate(URLInput.searchURL(for: text)), title: text,
                            subtitle: "Search with \(engine)", icon: "magnifyingglass", hint: "Search ↵"))
            // Arama önerileri arama satırının hemen altında, başlıksız (Arc ve Chrome gibi).
            for (index, suggestion) in suggestions.results.prefix(URLInput.isLikelyURL(text) || SiteShortcuts.match(text) != nil ? 2 : 5).enumerated() {
                top.append(Item(id: "suggestion-\(index)-\(suggestion)", kind: .navigate(URLInput.searchURL(for: suggestion)),
                                title: suggestion, icon: "magnifyingglass", hint: "Search ↵",
                                completion: suggestion, emphasizesCompletion: true))
            }
            result.append(Section(id: "top", title: nil, items: top))
        }

        let tabs = store.tabs
            .filter { tab in
                guard !text.isEmpty else { return tab.spaceID == store.currentSpaceID || tab.isFavorite }
                return tab.title.localizedCaseInsensitiveContains(text)
                    || (tab.displayURL?.absoluteString.localizedCaseInsensitiveContains(text) ?? false)
            }
            .prefix(text.isEmpty ? 5 : 3)
            .map { tab in
                Item(id: tab.id.uuidString, kind: .tab(tab), title: tab.title,
                     subtitle: tab.displayURL?.host()?.replacingOccurrences(of: "www.", with: ""),
                     hint: "Switch to tab ↵")
            }
        if !tabs.isEmpty {
            result.append(Section(id: "tabs", title: text.isEmpty ? "Open Tabs" : "Switch to Tab", items: Array(tabs)))
        }

        let openURLs = Set(store.tabs.compactMap { $0.displayURL?.absoluteString })
        var shownURLs = openURLs
        if let site = topSite(for: text), case .navigate(let url) = site.kind { shownURLs.insert(url.absoluteString) }
        if !text.isEmpty {
            let marks = BookmarkStore.shared.search(text, limit: 8)
                .filter { !shownURLs.contains($0.url.absoluteString) }
                .prefix(3)
                .map { bookmark in
                    Item(id: "bookmark-\(bookmark.id)", kind: .navigate(bookmark.url), title: bookmark.displayTitle,
                         subtitle: [bookmark.folder, bookmark.host].compactMap { $0 }.joined(separator: " · "),
                         icon: "bookmark", faviconURL: bookmark.url)
                }
            marks.forEach { if case .navigate(let url) = $0.kind { shownURLs.insert(url.absoluteString) } }
            if !marks.isEmpty {
                result.append(Section(id: "bookmarks", title: "Bookmarks", items: Array(marks)))
            }

            let history = HistoryStore.shared.search(text, limit: 10)
                .filter { !shownURLs.contains($0.id) }
                .prefix(3)
                .map { entry -> Item in
                    let host = entry.url.host()?.replacingOccurrences(of: "www.", with: "") ?? entry.url.absoluteString
                    return Item(id: "history-\(entry.id)", kind: .navigate(entry.url),
                                title: entry.title.isEmpty ? host : entry.title,
                                subtitle: host + entry.url.path(), icon: "clock", faviconURL: entry.url)
                }
            if !history.isEmpty {
                result.append(Section(id: "history", title: "History", items: Array(history)))
            }

            let archived = store.archive
                .filter { _ in result.flatMap(\.items).count < 10 }
                .filter { $0.title.localizedCaseInsensitiveContains(text) || $0.url.absoluteString.localizedCaseInsensitiveContains(text) }
                .prefix(2)
                .map { entry in
                    Item(id: "archive-\(entry.id)", kind: .action { store.restore(entry) },
                         title: entry.title, subtitle: entry.url.host()?.replacingOccurrences(of: "www.", with: ""),
                         icon: "archivebox", hint: "Reopen ↵")
                }
            if !archived.isEmpty {
                result.append(Section(id: "archive", title: "Archive", items: Array(archived)))
            }
        }

        // Komutlar: boşken birkaç öneri, yazınca yalnızca adı gerçekten uyanlar.
        let actions = availableActions.filter { text.isEmpty || $0.title.localizedCaseInsensitiveContains(text) }
        if !actions.isEmpty {
            result.append(Section(id: "actions", title: "Commands", items: Array(actions.prefix(text.isEmpty ? 3 : 3))))
        }
        return result
    }

    /// Geçmişte en çok girilen ve adı yazılanla başlayan site (Chrome'un satır içi tamamlaması gibi).
    private func topSite(for text: String) -> Item? {
        let lower = text.lowercased()
        guard lower.count >= 2, !lower.contains(" "), !lower.contains("/") else { return nil }
        let entry = HistoryStore.shared.search(lower, limit: 12).first { entry in
            let host = entry.url.host()?.lowercased().replacingOccurrences(of: "www.", with: "") ?? ""
            return host.hasPrefix(lower)
        }
        guard let entry, let host = entry.url.host()?.replacingOccurrences(of: "www.", with: "") else { return nil }
        guard host.lowercased() != lower || !URLInput.isLikelyURL(text) else { return nil }
        let siteURL = URL(string: "https://" + (entry.url.host() ?? host)) ?? entry.url
        return Item(id: "site-\(host)", kind: .navigate(siteURL), title: host,
                    subtitle: entry.title.isEmpty ? "Go to site" : entry.title,
                    hint: "Go ↵", completion: host, emphasizesCompletion: true, faviconURL: siteURL)
    }

    private var availableActions: [Item] {
        var items: [Item] = [
            Item(id: "new-space", kind: .action { store.addSpace() }, title: "Create New Space", icon: "square.stack.3d.up"),

            Item(id: "sidebar", kind: .action { store.toggleSidebar() },
                 title: store.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar",
                 icon: "sidebar.left", hint: "⌘S"),
        ]
        if let tab = store.selectedTab {
            items += [
                Item(id: "print", kind: .action { tab.printPage() }, title: "Print / Save as PDF", icon: "printer", hint: "⌘P"),
                Item(id: "favorite", kind: .action { store.toggleFavorite(tab) },
                     title: tab.isFavorite ? "Remove from Favorites" : "Add to Favorites", icon: "star"),
                Item(id: "translate", kind: .action { store.toggleTranslation(tab) },
                     title: PageTranslator.shared.isActive(tab) ? "Show Original" : "Translate Page",
                     icon: "translate", hint: "⌥⌘T"),
                Item(id: "ai-summary", kind: .action {
                    AIAssistant.shared.show(.chat)
                    AIAssistant.shared.send("Summarize this page")
                }, title: "Summarize This Page", subtitle: "Mira AI, on this Mac", icon: "sparkles"),
                Item(id: "reader", kind: .action { store.toggleReader(tab) },
                     title: tab.reader == nil ? "Reader Mode" : "Exit Reader Mode", icon: "doc.plaintext", hint: "⇧⌘R"),
                Item(id: "read-aloud", kind: .action { ReadAloud.shared.toggle(tab) },
                     title: ReadAloud.shared.tabID == tab.id ? "Stop Reading Aloud" : "Read Page Aloud",
                     subtitle: "Reads the article or selected text, on this Mac", icon: "speaker.wave.2", hint: "⌥⌘R"),
                Item(id: "boost", kind: .action { store.toggleBoost(tab) },
                     title: "Boost: Customize This Site", subtitle: "Colors, fonts, hiding elements and CSS", icon: "paintbrush.pointed", hint: "⇧⌘B"),
                Item(id: "dark", kind: .action { store.toggleSiteDarkMode(tab) },
                     title: SiteStyles.shared.isDark(for: tab.displayURL?.host() ?? "") ? "Turn Off Dark Mode on This Site" : "Dark Mode on This Site",
                     icon: "moon", hint: "⌥⌘N"),
                Item(id: "zap", kind: .action { store.startZapping(tab) },
                     title: "Hide Element on Page", subtitle: "Remove ads and annoying boxes", icon: "eye.slash", hint: "⌥⌘X"),
                Item(id: "share", kind: .action { store.share(tab) },
                     title: "Share and QR Code", icon: "qrcode", hint: "⇧⌘U"),
                Item(id: "capture", kind: .action { store.captureScreenshot(of: tab) },
                     title: "Take Screenshot", icon: "camera.viewfinder", hint: "⇧⌘2"),
                Item(id: "inspector", kind: .action { store.openWebInspector(for: tab) },
                     title: "Web Inspector", icon: "hammer", hint: "⌥⌘I"),
                Item(id: "bookmark", kind: .action { store.toggleBookmark(tab) },
                     title: BookmarkStore.shared.isBookmarked(tab.displayURL) ? "Remove Bookmark" : "Add Bookmark",
                     icon: "bookmark", hint: "⌥⌘D"),
                Item(id: "pin", kind: .action { store.togglePin(tab) },
                     title: tab.isPinned ? "Unpin Tab" : "Pin Tab", icon: "pin", hint: "⌘D"),
                Item(id: "copy", kind: .action { store.copyLink(of: tab) },
                     title: "Copy Link", icon: "link", hint: "⇧⌘C"),
                Item(id: "copy-md", kind: .action { store.copyMarkdownLink(of: tab) },
                     title: "Copy as Markdown Link", icon: "text.badge.checkmark", hint: "⌥⇧⌘C"),
                Item(id: "reading-add", kind: .action { store.addToReadingList(tab) },
                     title: "Add to Reading List", subtitle: "Read later", icon: "eyeglasses", hint: "⌥⌘L"),
            ]
        }
        items.append(Item(id: "side-panel", kind: .action { WebPanels.shared.toggle() },
                          title: "Notes and Web Panels", subtitle: "Notes, WhatsApp, Spotify… on the right edge",
                          icon: "sidebar.right", hint: "⌥⌘P"))
        if store.selectedTab?.displayURL != nil {
            items.append(Item(id: "panel-add", kind: .action { WebPanels.shared.addCurrentPage() },
                              title: "Add This Page as Web Panel", icon: "rectangle.righthalf.inset.filled"))
        }
        items.append(Item(id: "passwords", kind: .action { PasswordAutofill.openSettings() },
                          title: "Passwords", subtitle: "See saved passwords with Touch ID, import from Apple Passwords",
                          icon: "key.fill", hint: "⌥⌘K"))
        items.append(Item(id: "shortcuts", kind: .action { store.toggleShortcuts() },
                          title: "Keyboard Shortcuts", icon: "command", hint: "⌘/"))
        items.append(Item(id: "reading-list", kind: .action { store.showLibrary(.readingList) },
                          title: "Show Reading List", icon: "eyeglasses"))
        let duplicates = store.duplicateTabs.count
        if duplicates > 0 {
            items.append(Item(id: "close-duplicates", kind: .action { store.closeDuplicateTabs() },
                              title: "Close Duplicate Tabs",
                              subtitle: "\(duplicates) tabs show the same page; one of each is kept", icon: "square.on.square.dashed"))
        }
        if store.tabs.count > 1 {
            items.append(Item(id: "sleep-others", kind: .action { store.sleepOtherTabs() },
                              title: "Put Other Tabs to Sleep", subtitle: "Free memory; tabs reload when clicked", icon: "moon.zzz"))
        }
        if store.selectedTab != nil {
            items.append(Item(id: "find", kind: .action { store.showFind() }, title: "Find on Page", icon: "text.magnifyingglass", hint: "⌘F"))
            items.append(Item(id: "split", kind: .action { store.openSplitWithNewTab() },
                              title: "New Tab in Split View", icon: "rectangle.split.2x1", hint: "⌃⇧="))
        }
        if let tab = store.selectedTab, !tab.isPrivate, store.spaces.count > 1,
           ["http", "https"].contains(tab.displayURL?.scheme ?? ""),
           let site = Space.normalizedSite(tab.displayURL?.host() ?? "") {
            let routed = store.currentSpace.linkSites?.contains(site) == true
            items.append(Item(id: "route-site", kind: .action { store.toggleRoutingForCurrentSite() },
                              title: routed ? "Stop Opening \(site) in \(store.currentSpace.name)" : "Always Open \(site) in \(store.currentSpace.name)",
                              subtitle: "For links opened from other apps", icon: "arrow.triangle.branch"))
        }
        if store.split != nil {
            items.append(Item(id: "close-split", kind: .action { store.closeSplit() }, title: "Close Split View", icon: "rectangle"))
        }
        items.append(Item(id: "folder", kind: .action { store.createFolder() }, title: "New Folder", icon: "folder.badge.plus"))
        items.append(Item(id: "welcome", kind: .action { withAnimation(.easeOut(duration: 0.4)) { Preferences.shared.hasOnboarded = false } },
                          title: "Show Welcome Screen", subtitle: "Set up your space, bookmarks and default browser again", icon: "hand.wave"))
        items.append(Item(id: "import-arc", kind: .action { Task { await store.importFromArc() } },
                          title: "Import from Arc…", subtitle: "Spaces, folders, pinned tabs and favorites",
                          icon: "square.and.arrow.down.on.square"))
        items.append(Item(id: "get-extensions", kind: .action { SettingsOpener.shared.open(pane: "extensions") },
                          title: "Get Extensions…", subtitle: "Search, add and update extensions", icon: "puzzlepiece.extension"))
        items.append(Item(id: "extensions", kind: .action { ExtensionManager.shared.chooseAndInstall() },
                          title: "Load Extension from This Mac…", icon: "puzzlepiece.extension"))
        items.append(Item(id: "ai", kind: .action { AIAssistant.shared.show(.chat) },
                          title: "Chat with Mira AI", icon: "sparkles", hint: "⌘E"))
        items.append(Item(id: "agent", kind: .action { AIAssistant.shared.show(.agent) },
                          title: "Give Mira AI Agent a Task", icon: "cursorarrow.click.2", hint: "⇧⌘E"))
        if store.todayTabs.count >= 2 {
            items.append(Item(id: "ai-organize-tabs", kind: .action { TabOrganizer.shared.organize(in: store) },
                              title: "Tidy Tabs with AI",
                              subtitle: "Group and name today's tabs by topic, on this Mac",
                              icon: "sparkles.rectangle.stack", hint: "⌥⌘E"))
            items.append(Item(id: "domain-organize-tabs", kind: .action { TabOrganizer.shared.organizeByDomain(in: store) },
                              title: "Tidy Tabs by Site",
                              subtitle: "Group today's tabs by site and category",
                              icon: "square.stack.3d.up"))
        }
        if TabOrganizer.shared.undoState?.spaceID == store.currentSpaceID {
            items.append(Item(id: "undo-organize-tabs", kind: .action { TabOrganizer.shared.undo(in: store) },
                              title: "Undo Tab Tidy", icon: "arrow.uturn.backward"))
        }
        items.append(Item(id: "private", kind: .action { MiniWindows.shared.openPrivate(store: store) },
                          title: "New Private Window", icon: "eyeglasses", hint: "⇧⌘N"))
        items.append(Item(id: "history", kind: .action { store.showLibrary(.history) },
                          title: "Show History", icon: "clock", hint: "⌘Y"))
        items.append(Item(id: "bookmarks", kind: .action { store.showBookmarks() },
                          title: "Show Bookmarks", icon: "book", hint: "⌥⌘B"))
        items.append(Item(id: "library", kind: .action { store.toggleLibrary() },
                          title: "Library: Bookmarks, Downloads and Archive", icon: "books.vertical", hint: "⇧⌘L"))
        items.append(Item(id: "clear", kind: .action { store.clearTodayTabs() }, title: "Clear Today's Tabs", icon: "arrow.down.circle"))
        items.append(Item(id: "blocker", kind: .action { store.toggleBlocker() },
                          title: store.isBlockerEnabled ? "Turn Off Ad Blocker" : "Turn On Ad Blocker",
                          icon: "shield"))
        items.append(Item(id: "clear-history", kind: .action { HistoryStore.shared.clear() }, title: "Clear History", icon: "clock.arrow.circlepath"))
        for theme in SpaceTheme.all where theme.id != store.currentSpace.themeID {
            let spaceID = store.currentSpaceID
            items.append(Item(id: "theme-\(theme.id)", kind: .action { store.setTheme(theme.id, for: spaceID) },
                              title: "Theme: \(theme.name)", icon: "paintpalette"))
        }
        items += AppearanceMode.allCases.filter { $0 != Preferences.shared.appearance }.map { mode in
            Item(id: "appearance-\(mode.rawValue)", kind: .action { Preferences.shared.appearance = mode },
                 title: "Appearance: \(mode.name)", icon: mode.icon)
        }
        return items
    }

    private var flatItems: [Item] { cachedSections.flatMap(\.items) }

    // MARK: - Görünüm

    var body: some View {
        let currentSections = cachedSections
        let expanded = isExpanded
        let hasResults = !currentSections.isEmpty
        let offsets = currentSections.indices.map { index in
            currentSections[..<index].reduce(0) { $0 + $1.items.count }
        }

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: cachedIcon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .animation(.snappy(duration: 0.2), value: cachedIcon)
                    .frame(width: 18)
                TextField("", text: $query)
                    .placeholder("Search, enter an address or type a command…", isShown: query.isEmpty)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16.5))
                    .focused($isFocused)
                    .onSubmit { run(highlightedItem) }
                    .onKeyPress(.downArrow) { moveHighlight(1); return .handled }
                    .onKeyPress(.upArrow) { moveHighlight(-1); return .handled }
                    // ⇥: vurgulu öneriyi kutuya yaz (devamını yazmayı sürdürmek için).
                    .onKeyPress(.tab) {
                        guard let completion = highlightedItem?.completion else { return .ignored }
                        query = completion + (highlightedItem?.id.hasPrefix("site-") == true ? "" : " ")
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        if showsDefaults && text.isEmpty {
                            showsDefaults = false
                            highlighted = -1
                        } else {
                            store.hidePalette()
                        }
                        return .handled
                    }
                HStack(spacing: 4) {
                    KeyCap("↓")
                    Text("tabs")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .opacity(expanded ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: expanded)
                .onTapGesture { showsDefaults = true; highlighted = 0 }
                .allowsHitTesting(!expanded)
            }
            .padding(.horizontal, 20)
            .frame(height: 52)

            // Sonuçlar: satırlar anında güncellenir, yükseklik pencereden taşmaması için kaydırılabilir sınırlıdır.
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(.primary.opacity(0.08)).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(currentSections.enumerated()), id: \.element.id) { sectionIndex, section in
                                if let title = section.title {
                                    Text(title.uppercased(with: Locale(identifier: "en")))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 14)
                                        .padding(.top, 10)
                                        .padding(.bottom, 4)
                                }
                                ForEach(Array(section.items.enumerated()), id: \.element.id) { itemIndex, item in
                                    let index = offsets[sectionIndex] + itemIndex
                                    row(item, isHighlighted: index == highlighted)
                                        .id(index)
                                        .onTapGesture { run(item) }
                                        .onHover { if $0, highlighted != index, NSEvent.mouseLocation != parkedMouse { withAnimation(Self.highlightSpring) { highlighted = index } } }
                                }
                            }
                        }
                        .padding(8)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                    }
                    .scrollIndicators(.hidden)
                    // Fareyle vurgulanan satır zaten görünür. Onu ortaya kaydırmak satırları imlecin altından
                    // kaçırıyor, yeni satır vurgulanıyor ve liste kendi kendine kayıyordu.
                    .onChange(of: query) { proxy.scrollTo(0, anchor: .bottom) }
                    .onChange(of: keyboardMoves) {
                        if highlighted >= 0 {
                            withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(highlighted) }
                        }
                    }
                }
            }
            .frame(height: hasResults ? min(listHeight + 1, 440) : 0, alignment: .top)
            .opacity(hasResults ? 1 : 0)
            .clipped()
            .animation(Self.heightSpring, value: listHeight)
            .animation(Self.heightSpring, value: hasResults)
        }
        .frame(width: 620)
        .glassBackground(cornerRadius: hasResults ? 20 : 26)
        .animation(Self.heightSpring, value: hasResults)
        .shadow(color: .black.opacity(Theme.usesGlass ? 0.13 : 0.1), radius: 26, y: 12)
        .onAppear {
            suggestions.reset()
            query = store.paletteEditsCurrentTab ? (store.selectedTab?.displayURL?.absoluteString ?? "") : ""
            highlighted = store.paletteEditsCurrentTab ? 0 : -1
            showsDefaults = false
            refresh()
            Task { @MainActor in isFocused = true }
        }
        .onDisappear {
            suggestions.reset()
            store.discardPrerender()
        }
        .onChange(of: showsDefaults) { refresh() }
        // Boş kutuda Enter hiçbir şey çalıştırmasın; yazınca ilk öneri seçilir.
        .onChange(of: query) {
            highlighted = query.isEmpty ? (showsDefaults ? 0 : -1) : 0
            if query.isEmpty { showsDefaults = false }
            refresh()
            // Sekmenin kendi adresi gösterilirken öneri istenmez; kullanıcı yazmaya başlayınca istenir.
            if store.paletteEditsCurrentTab, query == store.selectedTab?.displayURL?.absoluteString {
                suggestions.reset()
            } else {
                // Site kısayolunda öneriler yalnızca aranan kısım için istenir ("yt kedi" → "kedi").
                let rest = SiteShortcuts.match(query)?.1 ?? ""
                suggestions.update(for: rest.isEmpty ? query : rest)
            }
        }
        // Öneriler gelince vurgu ilk satırda kalsın, listenin dışına düşmesin.
        .onChange(of: suggestions.results) {
            refresh()
        }
        // Vurgulanan satır geçmişten ya da yer imlerinden bir siteyse sayfa şimdiden yüklenmeye başlar.
        .onChange(of: highlightedItem?.id) { updatePrerender() }
    }

    /// Kutunun solundaki simge yazılana göre değişir: hesap, dönüştürme, saat ya da adres.
    private func computeIcon() -> String {
        let text = self.text
        if text.isEmpty { return "magnifyingglass" }
        if QuickCalculator.evaluate(text) != nil { return "equal" }
        if UnitConverter.convert(text) != nil { return "arrow.left.arrow.right" }
        if WorldClock.lookup(text) != nil { return "clock" }
        if SiteShortcuts.match(text) != nil { return "bolt.fill" }
        if !text.contains(" "), text.contains(".") || text.hasPrefix("localhost") { return "globe" }
        return "magnifyingglass"
    }

    /// Öneri başlıklarında yazılan kısım normal, tamamlanan kısım kalın (Chrome ve Arc gibi).
    private func title(for item: Item) -> Text {
        guard item.emphasizesCompletion else { return Text(item.title) }
        let lowerTitle = item.title.lowercased()
        let typed = text.lowercased()
        guard !typed.isEmpty, lowerTitle.hasPrefix(typed) else { return Text(item.title).fontWeight(.semibold) }
        let split = item.title.index(item.title.startIndex, offsetBy: typed.count)
        return Text(item.title[..<split]) + Text(item.title[split...]).fontWeight(.semibold)
    }

    @ViewBuilder
    private func row(_ item: Item, isHighlighted: Bool) -> some View {
        HStack(spacing: 12) {
            Group {
                if case .tab(let tab) = item.kind {
                    FaviconView(tab: tab, size: 16)
                } else if let faviconURL = item.faviconURL {
                    PaletteFavicon(url: faviconURL, fallback: item.icon)
                } else {
                    Image(systemName: item.icon)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                title(for: item)
                    .font(.system(size: 14))
                    .lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(item.hint)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .opacity(isHighlighted ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.primary.opacity(0.08))
                    .matchedGeometryEffect(id: "highlight", in: highlight)
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: - Davranış

    private var highlightedItem: Item? {
        let items = flatItems
        return items.indices.contains(highlighted) ? items[highlighted] : nil
    }

    /// Yalnızca daha önce gidilmiş ya da kaydedilmiş siteler önceden yüklenir; arama sorguları yüklenmez.
    private func updatePrerender() {
        guard let item = highlightedItem, case .navigate(let url) = item.kind,
              ["site-", "history-", "bookmark-"].contains(where: item.id.hasPrefix) else {
            store.prerender(nil)
            return
        }
        store.prerender(url)
    }

    private func moveHighlight(_ delta: Int) {
        if !isExpanded {
            guard delta > 0 else { return }
            showsDefaults = true
            highlighted = 0
            return
        }
        let count = flatItems.count
        guard count > 0 else { return }
        parkedMouse = NSEvent.mouseLocation
        keyboardMoves += 1
        withAnimation(Self.highlightSpring) {
            highlighted = highlighted < 0 ? (delta > 0 ? 0 : count - 1) : (highlighted + delta + count) % count
        }
    }

    private func run(_ item: Item?) {
        guard let item else { store.hidePalette(); return }
        switch item.kind {
        case .navigate(let url):
            store.openFromPalette(url)
        case .tab(let tab):
            store.hidePalette()
            store.select(tab)
        case .action(let perform):
            store.hidePalette()
            if item.id == "split" {
                // Komut çubuğu kapanıp yeniden (boş) açılsın.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(200))
                    perform()
                }
            } else {
                perform()
            }
        }
    }
}

/// Komut çubuğunda geçmiş ve yer imi satırlarının site simgesi.
private struct PaletteFavicon: View {
    let url: URL
    let fallback: String

    var body: some View {
        SiteFavicon(url: url) {
            Image(systemName: fallback)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(width: 16, height: 16)
    }
}

/// Küçük tuş başlığı ("↓").
private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        Text(key)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .frame(minWidth: 16, minHeight: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.08)))
    }
}

/// Komut çubuğunun açılıp kapanışı: hafif ölçek ve solma. Cam yüzeyde bulanıklık pahalı olduğu için kullanılmaz.
struct PaletteMorph: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isActive ? 0.96 : 1, anchor: .top)
            .opacity(isActive ? 0 : 1)
            .offset(y: isActive ? -6 : 0)
    }
}

extension AnyTransition {
    static var paletteMorph: AnyTransition {
        .modifier(active: PaletteMorph(isActive: true), identity: PaletteMorph(isActive: false))
    }
}
