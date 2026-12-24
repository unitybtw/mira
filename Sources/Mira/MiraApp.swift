import SwiftUI

@main
struct MiraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = BrowserStore()

    var body: some Scene {
        Window("Mira", id: "main") {
            ContentView()
                .modifier(TranslationHost())
                .environmentObject(store)
                .frame(minWidth: 800, minHeight: 500)
                .onAppear { appDelegate.attach(store) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 900)
        .commands { BrowserCommands(store: store) }

        // `Settings` sahnesi pencereyi sabit boyutlu ve eski "tercihler" çubuğuyla açar, kenar çubuğunun genişliğini de
        // yok sayar. Sıradan bir pencerede Apple'ın bugünkü bileşenleri eksiksiz çalışır.
        Window("Settings", id: SettingsOpener.windowID) {
            SettingsView()
                .environmentObject(store)
        }
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 800, height: 640)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private weak var store: BrowserStore?
    /// Uygulama soğuk açılırken gelen bağlantılar pencere hazır olunca açılır.
    private var pendingURLs: [URL] = []

    @MainActor
    func attach(_ store: BrowserStore) {
        guard self.store == nil else { return }
        self.store = store
        let urls = pendingURLs
        pendingURLs = []
        urls.forEach(store.openExternal)
    }

    /// Bağlantılar burada karşılanır: SwiftUI'nin onOpenURL'ü ana pencereyi öne getirip
    /// mini pencerenin üstünü örttüğü için kullanılmaz.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            guard let store else { pendingURLs += urls; return }
            urls.forEach(store.openExternal)
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Görünüm pencere çizilmeden önce ayarlanır; açılışta açık/koyu geçişi görünmez.
        MainActor.assumeIsolated { Preferences.shared.applyAppearance() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` ile paketlenmeden çalıştırıldığında da normal uygulama gibi davransın.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        MainActor.assumeIsolated { keepShortcutsFresh() }
    }

    private var keyMonitor: Any?

    /// SwiftUI menü öğelerinin açık/pasif durumunu yalnızca menü açılırken yeniler. Sekme yokken kurulan menüde ⌘R, ⌘D gibi
    /// kısayollar sekme açılınca da pasif kalırdı; bu yüzden kısayol menüye ulaşmadan hemen önce durumlar tazelenir.
    @MainActor
    private func keepShortcutsFresh() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if !event.isARepeat, !event.modifierFlags.isDisjoint(with: [.command, .control]) {
                MainActor.assumeIsolated { Self.refreshMenus() }
            }
            return event
        }
    }

    @MainActor
    private static func refreshMenus() {
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] { menu.delegate?.menuNeedsUpdate?(menu) }
    }

    /// İndirme sürerken çıkılırsa dosya yarıda kalır; önce sorulur.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let count = DownloadManager.shared.unfinishedCount
            guard count > 0 else { return .terminateNow }
            let alert = NSAlert()
            alert.messageText = count == 1 ? "Quit with an unfinished download?" : "Quit with \(count) unfinished downloads?"
            alert.informativeText = "Quitting now stops \(count == 1 ? "it" : "them"), and you'll have to start again."
            alert.addButton(withTitle: "Keep Mira Open")
            alert.addButton(withTitle: "Quit")
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { DownloadManager.shared.discardUnfinished() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct BrowserCommands: Commands {
    @ObservedObject var store: BrowserStore

    private var activeTab: BrowserTab? {
        MiniWindows.shared.keyTab ?? store.selectedTab
    }

    /// Yalnızca ana pencerede anlamlı komutlar için: önde küçük ya da gizli bir pencere varken nil, komut arkadaki sekmeye uygulanmaz.
    private var mainTab: BrowserTab? {
        MiniWindows.shared.keyTab == nil ? store.selectedTab : nil
    }

    /// Sonucu ana pencerede görünen komut.
    private func inMainWindow(_ action: () -> Void) {
        store.showMainWindow()
        action()
    }

    private func newTab() {
        // Gizli penceredeyken açılan yeni sayfa da gizli kalır.
        if MiniWindows.shared.keyTab?.isPrivate == true { MiniWindows.shared.openPrivate(store: store); return }
        inMainWindow { store.toggleNewTabPalette() }
    }

    private func openAddress() {
        if let tab = MiniWindows.shared.keyTab, tab.isPrivate { tab.addressFocusToken += 1; return }
        inMainWindow { store.showPalette(editCurrentTab: true) }
    }

    private var hasPage: Bool { activeTab?.displayURL != nil }
    private var hasMainPage: Bool { store.selectedTab?.displayURL != nil }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { SettingsOpener.shared.open() }
                .keyboardShortcut(",", modifiers: .command)
        }
        fileAndEditCommands
        viewCommands
        historyMenu
        bookmarksMenu
        spacesMenu
        tabMenu
        toolsMenu
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { inMainWindow { store.toggleShortcuts() } }
                .keyboardShortcut("/")
        }
    }

    @CommandsBuilder
    private var fileAndEditCommands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { newTab() }
                .keyboardShortcut("t")
            Button("New Private Window") { MiniWindows.shared.openPrivate(store: store) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Tab in Split View") { inMainWindow { store.openSplitWithNewTab() } }
                .keyboardShortcut("=", modifiers: [.control, .shift])
            Button("Open Address…") { openAddress() }
                .keyboardShortcut("l")
            Button("Open File…") { inMainWindow { store.openFiles() } }
                .keyboardShortcut("o")
            Divider()
            Button("Close Tab") { store.closeSelectedTab() }
                .keyboardShortcut("w")
        }
        CommandGroup(replacing: .printItem) {
            Button("Share and QR Code…") { store.share(mainTab) }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!hasMainPage)
            Button("Take Screenshot…") { store.captureScreenshot(of: activeTab) }
                .keyboardShortcut("2", modifiers: [.command, .shift])
                .disabled(!hasPage)
            Button("Save Page As…") { activeTab?.savePage() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(!hasPage)
            Button("Print…") { activeTab?.printPage() }
                .keyboardShortcut("p")
                .disabled(activeTab == nil)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Link") { store.copyLink(of: activeTab) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!hasPage)
            Button("Copy as Markdown Link") { store.copyMarkdownLink(of: activeTab) }
                .keyboardShortcut("c", modifiers: [.command, .shift, .option])
                .disabled(!hasPage)
        }
        CommandGroup(after: .textEditing) {
            Divider()
            Button("Find on Page") { store.showFind() }
                .keyboardShortcut("f")
            Button("Find Next") { store.find() }
                .keyboardShortcut("g")
                .disabled(!store.isFinding)
            Button("Find Previous") { store.find(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!store.isFinding)
        }
    }

    @CommandsBuilder
    private var viewCommands: some Commands {
        CommandGroup(before: .sidebar) {
            Button("Reload") { activeTab?.reload() }
                .keyboardShortcut("r")
                .disabled(!hasPage)
            Button("Reload Without Cache") { activeTab?.reloadIgnoringCache() }
                .keyboardShortcut("r", modifiers: [.command, .control])
                .disabled(!hasPage)
            Divider()
            Button("Toggle Sidebar") { inMainWindow { store.toggleSidebar() } }
                .keyboardShortcut("s")
            Button("Library") { inMainWindow { store.toggleLibrary() } }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Downloads") { inMainWindow { store.showLibrary(.downloads) } }
                .keyboardShortcut("j", modifiers: [.command, .shift])
            Button("Notes and Web Panels") { inMainWindow { WebPanels.shared.toggle() } }
                .keyboardShortcut("p", modifiers: [.command, .option])
            Divider()
            Button("Zoom In") { activeTab?.zoom(by: 0.1) }
                .keyboardShortcut("=")
            Button("Zoom Out") { activeTab?.zoom(by: -0.1) }
                .keyboardShortcut("-")
            Button("Actual Size") { activeTab?.resetZoom() }
                .keyboardShortcut("0")
            Divider()
            Button("Reader Mode") { store.toggleReader(mainTab) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasMainPage)
            Button("Read Page Aloud") { if let mainTab { ReadAloud.shared.toggle(mainTab) } }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(!hasMainPage)
            Button("Translate Page / Show Original") { store.toggleTranslation(activeTab) }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(!hasPage)
            Divider()
            Button("Dark Mode on This Site") { store.toggleSiteDarkMode(mainTab) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!hasMainPage)
            Button("Boost…") { store.toggleBoost(mainTab) }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(!hasMainPage)
            Button("Hide Element on Page…") { store.startZapping(mainTab) }
                .keyboardShortcut("x", modifiers: [.command, .option])
                .disabled(!hasMainPage)
            Divider()
        }
    }

    @CommandsBuilder
    private var historyMenu: some Commands {
        CommandMenu("History") {
            Button("Back") { activeTab?.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { activeTab?.goForward() }
                .keyboardShortcut("]")
            Button("Go to Pinned URL") {
                if let tab = store.selectedTab, tab.isAwayFromPinnedURL { tab.returnToPinnedURL() }
            }
            .disabled(!(store.selectedTab?.isAwayFromPinnedURL ?? false))
            Divider()
            Button("Reopen Closed Tab") { inMainWindow { store.reopenClosedTab() } }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!store.canReopenTab)
            Menu("Recently Closed") {
                ForEach(store.archive.prefix(12)) { entry in
                    Button(Self.menuTitle(entry)) { inMainWindow { store.restore(entry) } }
                }
            }
            .disabled(store.archive.isEmpty)
            Divider()
            Button("Show All History") { inMainWindow { store.showLibrary(.history) } }
                .keyboardShortcut("y")
        }
    }

    private static func menuTitle(_ entry: ArchivedTab) -> String {
        let title = entry.title.isEmpty ? (entry.url.host() ?? entry.url.absoluteString) : entry.title
        return title.count > 56 ? String(title.prefix(55)) + "…" : title
    }

    @CommandsBuilder
    private var bookmarksMenu: some Commands {
        CommandMenu("Bookmarks") {
            Button("Add / Remove Bookmark") { store.toggleBookmark(activeTab) }
                // ⌥⌘D macOS'ta Dock'u gizler ve Mira'ya hiç ulaşmaz.
                .keyboardShortcut("b", modifiers: [.command, .control])
                .disabled(!hasPage)
            Button("Show Bookmarks") { inMainWindow { store.showBookmarks() } }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Divider()
            Button("Add to Reading List") { store.addToReadingList(activeTab) }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(!hasPage)
            Button("Show Reading List") { inMainWindow { store.showLibrary(.readingList) } }
            Divider()
            Button("Import from Arc…") { Task { await store.importFromArc() } }
        }
    }

    @CommandsBuilder
    private var spacesMenu: some Commands {
        CommandMenu("Spaces") {
            Button("New Space") { inMainWindow { store.addSpace() } }
                .keyboardShortcut("n", modifiers: [.command, .control])
            Button("Next Space") { store.selectAdjacentSpace(1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Previous Space") { store.selectAdjacentSpace(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Divider()
            ForEach(Array(store.spaces.enumerated()), id: \.element.id) { index, space in
                if index < 9 {
                    Button(space.name) { store.switchToSpace(space.id) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control)
                }
            }
        }
    }

    @CommandsBuilder
    private var tabMenu: some Commands {
        CommandMenu("Tab") {
            Button("Pin / Unpin") {
                if let mainTab { store.togglePin(mainTab) }
            }
            .keyboardShortcut("d")
            .disabled(store.selectedTab == nil)
            Button("Add to / Remove from Favorites") {
                if let mainTab { store.toggleFavorite(mainTab) }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(store.selectedTab == nil)
            Button("Rename…") {
                if let mainTab { store.renameTab(mainTab) }
            }
            .disabled(store.selectedTab?.isFavorite != false)
            Button("Mute / Unmute") {
                if let tab = activeTab { tab.setMuted(!tab.isMuted) }
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(activeTab == nil)
            Button("Close Split View") { store.closeSplit() }
                .keyboardShortcut("-", modifiers: [.control, .shift])
                .disabled(store.split == nil)
            Divider()
            Button("Tidy Tabs with AI") { TabOrganizer.shared.organize(in: store) }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(store.todayTabs.count < 2)
            Button("Put Other Tabs to Sleep") { store.sleepOtherTabs() }
            Button("Close Duplicate Tabs") { store.closeDuplicateTabs() }
            Button("Clear Today's Tabs") { if MiniWindows.shared.keyTab == nil { store.clearTodayTabs() } }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Next Tab") { store.selectAdjacentTab(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Previous Tab") { store.selectAdjacentTab(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Menu("Go to Tab") {
                ForEach(1..<10, id: \.self) { number in
                    Button("Tab \(number)") { store.selectTab(number: number) }
                        .keyboardShortcut(KeyEquivalent(Character(String(number))))
                }
            }
        }
    }

    @CommandsBuilder
    private var toolsMenu: some Commands {
        CommandMenu("Tools") {
            Button("Mira AI") { inMainWindow { AIAssistant.shared.toggle() } }
                .keyboardShortcut("e")
            Button("Mira AI Agent") { inMainWindow { AIAssistant.shared.show(.agent) } }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Divider()
            Button("Passwords…") { PasswordAutofill.openSettings() }
                .keyboardShortcut("k", modifiers: [.command, .option])
            Button("Extensions…") { SettingsOpener.shared.open(pane: "extensions") }
            Button("Add This Page as Web Panel") { WebPanels.shared.addCurrentPage() }
                .disabled(!hasMainPage)
            Divider()
            Button("View Page Source") { activeTab?.showSource() }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(!hasPage)
            Button("Web Inspector") { store.openWebInspector(for: activeTab) }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(activeTab == nil)
        }
    }
}
