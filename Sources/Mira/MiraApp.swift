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

        Settings {
            SettingsView()
                .environmentObject(store)
        }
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
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct BrowserCommands: Commands {
    @ObservedObject var store: BrowserStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { store.showPalette(editCurrentTab: false) }
                .keyboardShortcut("t")
            Button("New Private Window") { MiniWindows.shared.openPrivate(store: store) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Reopen Closed Tab") { store.reopenClosedTab() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Divider()
            Button("Close Tab") { store.closeSelectedTab() }
                .keyboardShortcut("w")
        }

        CommandGroup(replacing: .printItem) {
            Button("Print…") { (MiniWindows.shared.keyTab ?? store.selectedTab)?.printPage() }
                .keyboardShortcut("p")
                .disabled(store.selectedTab == nil)
        }

        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { store.toggleShortcuts() }
                .keyboardShortcut("/")
        }
        CommandGroup(before: .sidebar) {
            Button("Toggle Sidebar") { store.toggleSidebar() }
                .keyboardShortcut("s")
            Button("Library") { store.toggleLibrary() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
            Button("Zoom In") { store.selectedTab?.zoom(by: 0.1) }
                .keyboardShortcut("=")
            Button("Zoom Out") { store.selectedTab?.zoom(by: -0.1) }
                .keyboardShortcut("-")
            Button("Actual Size") { store.selectedTab?.resetZoom() }
                .keyboardShortcut("0")
            Divider()
        }

        CommandMenu("Spaces") {
            Button("New Space") { store.addSpace() }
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

        CommandGroup(after: .textEditing) {
            Divider()
            Button("Find on Page") { store.showFind() }
                .keyboardShortcut("f")
            Button("Find Next") { store.find() }
                .keyboardShortcut("g")
                .disabled(!store.isFindVisible)
            Button("Find Previous") { store.find(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!store.isFindVisible)
        }

        CommandMenu("Tab") {
            Button("Address Bar") { store.showPalette(editCurrentTab: true) }
                .keyboardShortcut("l")
            Button("New Tab in Split View") { store.openSplitWithNewTab() }
                .keyboardShortcut("=", modifiers: [.control, .shift])
            Button("Close Split View") { store.closeSplit() }
                .keyboardShortcut("-", modifiers: [.control, .shift])
                .disabled(store.split == nil)
            Button("Mute / Unmute") {
                if let tab = store.selectedTab { tab.setMuted(!tab.isMuted) }
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Reload") { store.selectedTab?.reload() }
                .keyboardShortcut("r")
            Button("Back") { store.selectedTab?.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { store.selectedTab?.goForward() }
                .keyboardShortcut("]")
            Divider()
            Button("Pin / Unpin") {
                if let tab = store.selectedTab { store.togglePin(tab) }
            }
            .keyboardShortcut("d")
            Button("Add to / Remove from Favorites") {
                if let tab = store.selectedTab { store.toggleFavorite(tab) }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Add / Remove Bookmark") { store.toggleBookmark(MiniWindows.shared.keyTab ?? store.selectedTab) }
                .keyboardShortcut("d", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Passwords…") { PasswordAutofill.openSettings() }
                .keyboardShortcut("k", modifiers: [.command, .option])
            Button("Notes and Web Panels") { WebPanels.shared.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .option])
            Button("Add This Page as Web Panel") { WebPanels.shared.addCurrentPage() }
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Mira AI") { AIAssistant.shared.toggle() }
                .keyboardShortcut("e")
            Button("Mira AI Agent") { AIAssistant.shared.show(.agent) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Tidy Tabs with AI") { TabOrganizer.shared.organize(in: store) }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(store.todayTabs.count < 2)
            Button("Translate Page / Show Original") { store.toggleTranslation(MiniWindows.shared.keyTab ?? store.selectedTab) }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Reader Mode") { store.toggleReader(store.selectedTab) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Read Page Aloud") { ReadAloud.shared.toggle(store.selectedTab) }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Boost…") { store.toggleBoost(store.selectedTab) }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Dark Mode on This Site") { store.toggleSiteDarkMode(store.selectedTab) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Hide Element on Page…") { store.startZapping(store.selectedTab) }
                .keyboardShortcut("x", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Share and QR Code…") { store.share(store.selectedTab) }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Take Screenshot") { store.captureScreenshot(of: MiniWindows.shared.keyTab ?? store.selectedTab) }
                .keyboardShortcut("2", modifiers: [.command, .shift])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Web Inspector") { store.openWebInspector(for: MiniWindows.shared.keyTab ?? store.selectedTab) }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(store.selectedTab == nil)
            Button("History") { store.libraryPage = .history; if !store.isLibraryVisible { store.toggleLibrary() } }
                .keyboardShortcut("y")
            Button("Show Bookmarks") { store.showBookmarks() }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Button("Put Other Tabs to Sleep") { store.sleepOtherTabs() }
            Button("Close Duplicate Tabs") { store.closeDuplicateTabs() }
            Button("Clear Today's Tabs") { store.clearTodayTabs() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Copy Link") { store.copyLink(of: store.selectedTab) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("Copy as Markdown Link") { store.copyMarkdownLink(of: store.selectedTab) }
                .keyboardShortcut("c", modifiers: [.command, .shift, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Add to Reading List") { store.addToReadingList(store.selectedTab) }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(store.selectedTab?.displayURL == nil)
            Button("Reading List") { store.libraryPage = .readingList; if !store.isLibraryVisible { store.toggleLibrary() } }
            Button("Go to Pinned URL") {
                if let tab = store.selectedTab, tab.isAwayFromPinnedURL { tab.returnToPinnedURL() }
            }
                .disabled(!(store.selectedTab?.isAwayFromPinnedURL ?? false))
            Divider()
            Button("Next Tab") { store.selectAdjacentTab(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Previous Tab") { store.selectAdjacentTab(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Divider()
            ForEach(1..<10, id: \.self) { number in
                Button("Tab \(number)") { store.selectTab(number: number) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
            }
        }
    }
}
