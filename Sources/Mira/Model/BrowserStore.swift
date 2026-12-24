import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Tüm alanları, sekmeleri, seçimi ve oturum kaydını yöneten merkez.
@MainActor
final class BrowserStore: ObservableObject {
    @Published var tabs: [BrowserTab] = [] {
        didSet {
            guard !markedIDs.isEmpty else { return }
            let gone = markedIDs.subtracting(tabs.map(\.id))
            if !gone.isEmpty { setMarks(markedIDs.subtracting(gone), anchor: markAnchor) }
        }
    }
    /// Kenar çubuğunda ⌘ ya da ⇧ ile birlikte seçilen sekmeler (`TabSelection.swift`).
    @Published private(set) var markedIDs: Set<UUID> = []
    /// ⇧ ile seçilen aralığın başladığı sekme.
    private(set) var markAnchor: UUID?
    /// Sürükleme başladığı andaki sıra: sürüklerken satırlar yer değiştirse de seçim kendi sırasını korur.
    private(set) var dragOrder: [UUID] = []
    @Published private(set) var spaces: [Space]
    @Published private(set) var currentSpaceID: UUID {
        didSet { if oldValue != currentSpaceID { setMarks([], anchor: nil) } }
    }
    /// Alan değişirken yeni içeriğin hangi kenardan geleceği.
    @Published private(set) var spaceTransitionEdge: Edge = .trailing
    @Published var selectedID: UUID? {
        didSet {
            selectedTab?.loadIfNeeded()
            if let activeSplit {
                activeSplit.leading.loadIfNeeded()
                activeSplit.trailing.loadIfNeeded()
            }
            selectedTab?.lastActive = Date()
            if oldValue != selectedID {
                setMarks([], anchor: nil)
                let previous = oldValue.flatMap { old in tabs.first { $0.id == old } }
                previous?.lastActive = Date()
                previous?.captureThumbnail()
                tabHover = nil
                handlePictureInPicture(leaving: previous)
                if let selectedTab { ExtensionManager.shared.didActivate(selectedTab, previous: previous) }
                if boostTabID != nil { closeBoost() }
                if captureSession?.tab.isMini == false { endCapture() }
                if isFindVisible {
                    if split?.contains(selectedID) == true {
                        // Bölünmüş görünümde öteki sayfaya geçildi: kutu kalır, eski sayfanın vurgusu ve sayısı kalkar.
                        previous?.clearFindSelection()
                        pageChangedDuringFind()
                    } else {
                        closeFind(clearing: previous)
                    }
                }
                // Başka sekmeye geçildikten sonra kapanan pencere kullanıcıyı açan sayfaya geri götürmez.
                previous?.openerID = nil
            }
            if let selectedID { lastSelection[currentSpaceID] = selectedID }
        }
    }
    /// Yan yana açık iki sekme.
    @Published private(set) var split: SplitPair?
    @Published private(set) var isFindVisible = false
    @Published var findText = ""
    @Published private(set) var findResult: FindResult?
    /// Bul kutusu küçük ya da gizli bir pencerede açıksa oradaki sekme; ana penceredeki kutu `isFindVisible` ile görünür.
    @Published private(set) var miniFindTab: BrowserTab?
    var isFinding: Bool { isFindVisible || miniFindTab != nil }
    private var findTarget: BrowserTab? { miniFindTab ?? selectedTab }
    /// Değişince sayfada bul kutusu odaklanır.
    @Published private(set) var findFocusToken = 0
    @Published private(set) var isBlockerEnabled = ContentBlocker.shared.isEnabled
    @Published private(set) var isPaletteVisible = false
    @Published private(set) var paletteEditsCurrentTab = false
    /// Her açılışta artar: kapanırken yeniden açılan çubuk eski yazıyı ve seçimi taşımaz.
    private(set) var paletteSession = 0
    @Published private(set) var isSidebarVisible = true
    /// Adres çubuğundaki paylaş / QR paneli.
    @Published var isSharePresented = false
    /// Boost paneli açık olan sekme (Arc'taki gibi sayfanın üstünde yüzer).
    @Published private(set) var boostTabID: UUID?
    /// Kenar çubuğunda üzerinde beklenen sekme: önizleme kartı gösterilir (Zen ve Edge gibi).
    struct TabHover: Equatable { let tabID: UUID; let midY: CGFloat }
    @Published private(set) var tabHover: TabHover?
    /// ⌘/ klavye kısayolları ekranı.
    @Published private(set) var isShortcutsVisible = false
    private var tabHoverEndTask: Task<Void, Never>?
    /// Trafik ışıklarının gerçek konumu; üst satır buna hizalanır.
    @Published private(set) var titlebar = TitlebarMetrics()
    @Published private(set) var sidebarWidth: CGFloat = Theme.sidebarWidth
    /// Kenar çubuğunda sekmeler yerine Kitaplık (indirilenler, arşiv) gösteriliyor mu?
    @Published private(set) var isLibraryVisible = false
    /// Kitaplık açıldığında gösterilecek sayfa.
    @Published var libraryPage = LibraryView.Page.bookmarks
    /// Kapatılan ve otomatik arşivlenen sekmeler; en yenisi başta.
    @Published private(set) var archive: [ArchivedTab] = []
    /// Sayfanın üstünde açılan önizleme (Arc'taki Peek).
    @Published private(set) var peekTab: BrowserTab?
    /// Açık ekran görüntüsü seçimi (`PageCapture.swift`).
    @Published private(set) var captureSession: CaptureSession?
    @Published private(set) var toast: Toast?
    /// Sabit sekme klasörleri (Arc'taki gibi).
    @Published private(set) var folders: [TabFolder] = []
    /// Bugünün sekmelerindeki (yapay zekâ destekli) sekme grupları.
    @Published private(set) var groups: [TabGroup] = []
    /// Mini oynatıcıda gösterilen (en son ses çalan) sekme.
    @Published private(set) var nowPlayingID: UUID?

    private var lastSelection: [UUID: UUID] = [:]
    private var toastTask: Task<Void, Never>?
    /// Bu oturumda kapatılanlar, en yenisi sonda.
    private var closedBatches: [ClosedBatch] = []
    private var isRecordingClose = false
    private var keyMonitor: Any?
    private var archiveTimer: Timer?
    private var sleepTimer: Timer?
    private var saveTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?
    private var swipeMonitor: Any?
    private var clickMonitor: Any?
    private var flagsMonitor: Any?
    private var resignObserver: Any?
    private var pendingSplitFromID: UUID?
    private var swipeAccumulator: CGFloat = 0
    private var swipeConsumed = false

    // MARK: - Animasyonlar

    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.86)
    static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.88)

    // MARK: - Türetilmiş durum

    var currentSpace: Space { spaces.first { $0.id == currentSpaceID } ?? spaces[0] }
    /// Yeni alan oluşturulurken seçilen renk tüm pencerede canlı önizlenir.
    var theme: SpaceTheme {
        (spaceDraft.map { SpaceTheme.named($0.themeID) } ?? currentSpace.theme).adapted(to: colorScheme)
    }
    /// Pencerenin etkin görünümü (sistem ya da Ayarlar'daki seçim); temalar buna uyar.
    /// Açılışta doğru değerle başlar; yoksa koyu modda ilk karede açık tema yanıp söner.
    @Published var colorScheme: ColorScheme = BrowserStore.launchColorScheme()
    /// İlk kare hazır olunca true olur; açılış animasyonu buna bağlı.
    @Published var hasLaunched = false

    private static func launchColorScheme() -> ColorScheme {
        Preferences.shared.applyAppearance()
        let match = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            ?? NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? .dark : .light
    }
    @Published var spaceDraft: SpaceDraft?
    var selectedTab: BrowserTab? { tabs.first { $0.id == selectedID } }
    var favoriteTabs: [BrowserTab] { tabs.filter(\.isFavorite) }
    /// Bu alanın sabit sekmeleri, kenar çubuğundaki sırayla: önce klasörlerdekiler, sonra diğerleri.
    var pinnedTabs: [BrowserTab] {
        currentFolders.flatMap { tabs(in: $0) } + loosePinnedTabs
    }
    var currentFolders: [TabFolder] { folders(in: currentSpaceID) }
    func folders(in spaceID: UUID) -> [TabFolder] { folders.filter { $0.spaceID == spaceID } }
    var loosePinnedTabs: [BrowserTab] { loosePinnedTabs(in: currentSpaceID) }
    func loosePinnedTabs(in spaceID: UUID) -> [BrowserTab] {
        let folderIDs = Set(folders(in: spaceID).map(\.id))
        return tabs.filter {
            !$0.isFavorite && $0.isPinned && $0.spaceID == spaceID && !($0.folderID.map(folderIDs.contains) ?? false)
        }
    }
    func tabs(in folder: TabFolder) -> [BrowserTab] {
        tabs.filter { !$0.isFavorite && $0.isPinned && $0.folderID == folder.id && $0.spaceID == folder.spaceID }
    }
    var todayTabs: [BrowserTab] { todayTabs(in: currentSpaceID) }
    func todayTabs(in spaceID: UUID) -> [BrowserTab] { tabs.filter { !$0.isFavorite && !$0.isPinned && $0.spaceID == spaceID } }
    var currentGroups: [TabGroup] { groups(in: currentSpaceID) }
    func groups(in spaceID: UUID) -> [TabGroup] { groups.filter { $0.spaceID == spaceID } }
    func tabs(in group: TabGroup) -> [BrowserTab] {
        tabs.filter { !$0.isFavorite && !$0.isPinned && $0.groupID == group.id && $0.spaceID == group.spaceID }
    }
    var ungroupedTodayTabs: [BrowserTab] { ungroupedTodayTabs(in: currentSpaceID) }
    func ungroupedTodayTabs(in spaceID: UUID) -> [BrowserTab] {
        let groupIDs = Set(groups(in: spaceID).map(\.id))
        return tabs.filter {
            !$0.isFavorite && !$0.isPinned && $0.spaceID == spaceID && !($0.groupID.map(groupIDs.contains) ?? false)
        }
    }
    /// Seçili sekme bir bölünmüş görünümün parçasıysa ve her iki bölme de mevcut alanda geçerliyse o ikili.
    var activeSplit: (leading: BrowserTab, trailing: BrowserTab)? {
        guard let split, split.contains(selectedID),
              let leading = tabs.first(where: { $0.id == split.leading }),
              let trailing = tabs.first(where: { $0.id == split.trailing }),
              (leading.isFavorite || leading.spaceID == currentSpaceID),
              (trailing.isFavorite || trailing.spaceID == currentSpaceID) else { return nil }
        return (leading, trailing)
    }

    /// Kenar çubuğundaki görünür sıra.
    var orderedTabs: [BrowserTab] {
        favoriteTabs + pinnedTabs + currentGroups.flatMap { tabs(in: $0) } + ungroupedTodayTabs
    }

    init() {
        let first = Space(name: "Personal", icon: Space.icons[0], themeID: SpaceTheme.all[0].id)
        spaces = [first]
        currentSpaceID = first.id

        restoreSession()
        if tabs.isEmpty && Preferences.shared.hasOnboarded { showPalette(editCurrentTab: false) }
        DownloadManager.shared.store = self
        MediaCenter.shared.store = self
        ExtensionManager.shared.store = self
        PageTranslator.shared.store = self
        AIAssistant.shared.store = self
        HistoryStore.shared.onErase = { [weak self] since in self?.forgetClosedTabs(since: since) }
        WebPanels.shared.store = self
        PasswordAutofill.shared.store = self
        ExtensionManager.shared.loadInstalled()
        archiveStaleTabs()
        HistoryStore.shared.removeExpired()
        archiveTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.archiveStaleTabs()
                HistoryStore.shared.removeExpired()
            }
        }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleepIdleTabs() }
        }

        Task { [weak self] in
            await ContentBlocker.shared.prepare()
            self?.tabs.forEach { ContentBlocker.shared.apply(to: $0.webView) }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveSession() }
        }
    }

    // MARK: - Sekmeler

    @discardableResult
    func openTab(
        url: URL?,
        configuration: WKWebViewConfiguration? = nil,
        after anchor: BrowserTab? = nil,
        select: Bool = true,
        existing: BrowserTab? = nil
    ) -> BrowserTab {
        let tab = existing ?? BrowserTab(url: url, spaceID: currentSpaceID, configuration: configuration, store: self)
        // Önizlemeden açılan yeni pencere görünsün diye önizleme kapanır.
        if select, peekTab != nil { closePeek() }
        withAnimation(Self.spring) {
            if let anchor, !anchor.isFavorite, !anchor.isPinned, let index = tabs.firstIndex(where: { $0.id == anchor.id }) {
                tab.spaceID = anchor.spaceID
                tab.groupID = anchor.groupID
                tabs.insert(tab, at: index + 1)
            } else {
                // Sabit sekmelerden veya favorilerden açılan bağlantılar kalıcı sabit sekme olmaz;
                // mevcut alanın "bugün" listesinin en üstünde normal sekme olarak açılır.
                if let anchor, !anchor.isFavorite { tab.spaceID = anchor.spaceID }
                tabs.insert(tab, at: 0)
            }
            // Küçük pencereden gelen sekmenin alanı bu arada silinmiş olabilir.
            if !spaces.contains(where: { $0.id == tab.spaceID }) { tab.spaceID = currentSpaceID }
            if select {
                if !tab.isFavorite, tab.spaceID != currentSpaceID {
                    lastSelection[tab.spaceID] = tab.id
                    moveToSpace(tab.spaceID)
                }
                selectedID = tab.id
            }
        }
        ExtensionManager.shared.didOpen(tab)
        tab.finishPrerender()
        scheduleSave()
        return tab
    }

    // MARK: - Önceden yükleme

    /// Komut çubuğunda en üstte duran site için arka planda yüklenen sekme (Chrome'un önceden yüklemesi gibi).
    private var prerendered: (url: URL, tab: BrowserTab)?
    private var prerenderTask: Task<Void, Never>?

    /// Komut çubuğu en üst öneriyi bildirir. Öneri kısa bir süre değişmezse sayfa yüklenmeye başlar;
    /// hızlı yazarken her harfte yeni sayfa açılmaz. nil ya da uygun olmayan adres bekleyeni bırakır.
    func prerender(_ url: URL?) {
        prerenderTask?.cancel()
        guard let url, Preferences.shared.preloadsTopResult, !paletteEditsCurrentTab,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            discardPrerender()
            return
        }
        if prerendered?.url == url { return }
        prerenderTask = Task { @MainActor [weak self] in
            // Kartın açılma hareketi bitene kadar beklenir; web görünümü yaratmak o karede takılma yapıyordu.
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, self.isPaletteVisible else { return }
            self.discardPrerender()
            let dataStore = self.dataStore(forSpace: self.currentSpaceID, favorite: false)
            let configuration = BrowserTab.makeConfiguration(dataStore: dataStore)
            let tab = BrowserTab(url: nil, spaceID: self.currentSpaceID, configuration: configuration, store: self)
            tab.isPrerender = true
            tab.webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
            ContentBlocker.shared.apply(to: tab.webView, host: url.host())
            tab.load(url)
            self.prerendered = (url, tab)
        }
    }

    func discardPrerender() {
        prerenderTask?.cancel()
        guard let tab = prerendered?.tab else { return }
        prerendered = nil
        tab.tearDown()
    }

    /// Bu adres için önceden yüklenmiş sekme varsa onu verir (bir kez).
    private func takePrerender(for url: URL) -> BrowserTab? {
        prerenderTask?.cancel()
        guard let entry = prerendered, entry.url == url, entry.tab.spaceID == currentSpaceID else {
            discardPrerender()
            return nil
        }
        prerendered = nil
        entry.tab.webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        return entry.tab
    }

    func select(_ tab: BrowserTab) {
        withAnimation(Self.snappy) {
            if !tab.isFavorite, tab.spaceID != currentSpaceID {
                // Alan değişirken orada en son açık olan sayfa bir anlığına seçilip boşuna yüklenmesin.
                lastSelection[tab.spaceID] = tab.id
                moveToSpace(tab.spaceID)
            }
            selectedID = tab.id
        }
    }

    /// Arc'taki gibi: bugünün sekmeleri kapanıp arşive gider; sabit sekmeler ve favoriler
    /// listede kalır, yalnızca bellekten atılır.
    func close(_ tab: BrowserTab) {
        if tab === peekTab { closePeek(); return }
        if tab.isPinned || tab.isFavorite {
            unload(tab)
        } else {
            remove(tab)
        }
    }

    func setMarks(_ ids: Set<UUID>, anchor: UUID?) {
        markAnchor = ids.isEmpty ? nil : anchor
        if markedIDs != ids { withAnimation(.easeOut(duration: 0.12)) { markedIDs = ids } }
    }

    /// Birden çok sekmeyi kapatır. Sıradaki sekme önce seçilir; yoksa birazdan kapanacak komşular boşuna yüklenir.
    func closeTabs(_ list: [BrowserTab]) {
        guard !list.isEmpty else { return }
        // Sabit sekmeler listede kalır; yalnızca gerçekten kapananlar geri getirilir.
        let closing = list.filter { !$0.isPinned && !$0.isFavorite }
        let batch = recordClosing(closing) {
            leaveSelection(of: list)
            list.filter { $0.isPinned || $0.isFavorite }.forEach(close)
            removeTogether(closing)
        }
        clearMarks()
        showToast(list.count == 1 ? "Closed 1 tab" : "Closed \(list.count) tabs", icon: "xmark.square", undoing: batch)
    }

    /// Açık sekme bu listedeyse listede olmayan en yakın sekmeye geçer.
    func leaveSelection(of list: [BrowserTab]) {
        let ids = Set(list.map(\.id))
        let partner = split.flatMap { pair in [pair.leading, pair.trailing].first { !ids.contains($0) } }
        let leavesSplit = split.map { ids.contains($0.leading) || ids.contains($0.trailing) } ?? false
        let isLeaving = selectedID.map(ids.contains) ?? false
        let next = isLeaving ? ((leavesSplit ? partner : nil) ?? selectedTab.flatMap { nextSelection(replacing: $0, excluding: ids) }?.id) : nil
        suppressesAutoPiP = true
        withAnimation(Self.spring) {
            if leavesSplit { split = nil }
            if isLeaving { selectedID = next }
        }
        suppressesAutoPiP = false
    }

    func addGroup(_ group: TabGroup, then fill: () -> Void) {
        groups.append(group)
        fill()
    }

    /// Birden çok sekmeyi listeden tek adımda kaldırır; tek tek kaldırmak arayüzü her sekmede yeniden hesaplatıyordu.
    /// Seçim daha önce `leaveSelection(of:)` ile kapananların dışına taşınmış olmalıdır.
    private func removeTogether(_ list: [BrowserTab]) {
        guard !list.isEmpty else { return }
        addToArchive(list.filter { !$0.isPinned && !$0.isFavorite })
        list.forEach {
            $0.cancelPermissionRequest()
            ExtensionManager.shared.didClose($0)
        }
        let ids = Set(list.map(\.id))
        if let nowPlayingID, ids.contains(nowPlayingID) { self.nowPlayingID = nil }
        withAnimation(Self.spring) {
            tabs.removeAll { ids.contains($0.id) }
            pruneEmptyGroups()
        }
        // Ses çalan ve kamera kullanan sayfalar hemen durur; ötekiler animasyon takılmasın diye sırayla boşaltılır.
        let active = list.filter { $0.media != nil || $0.isCapturing }
        active.forEach { $0.tearDown() }
        let rest = list.filter { tab in !active.contains { $0 === tab } }
        Task { @MainActor in
            for tab in rest {
                tab.tearDown()
                try? await Task.sleep(for: .milliseconds(6))
            }
        }
        scheduleSave()
    }

    /// Sekmeyi listeden tamamen kaldırır.
    func remove(_ tab: BrowserTab) {
        guard tabs.contains(where: { $0.id == tab.id }) else { return }
        if !isRecordingClose { recordClosing([tab]) { remove(tab) }; return }
        if !tab.isPinned && !tab.isFavorite { addToArchive(tab) }
        let fallback = selectedID == tab.id ? nextSelection(replacing: tab) : nil
        tab.stopLoading()
        tab.cancelPermissionRequest()

        ExtensionManager.shared.didClose(tab)
        if nowPlayingID == tab.id { nowPlayingID = nil }
        withAnimation(Self.spring) {
            let partner = endSplit(containing: tab)
            tabs.removeAll { $0.id == tab.id }
            pruneEmptyGroups()
            if selectedID == tab.id || selectedTab == nil {
                selectedID = partner ?? fallback?.id
            }
        }
        tab.tearDown()
        scheduleSave()
    }

    /// Sabit sekmeyi ya da favoriyi listeden siler; bildirimden geri alınabilir.
    func deletePinned(_ tab: BrowserTab) {
        let name = tab.isFavorite ? "favorite" : "pinned tab"
        let batch = recordClosing([tab]) { remove(tab) }
        showToast("Deleted \(name)", icon: "trash", undoing: batch)
    }

    private func unload(_ tab: BrowserTab) {
        let fallback = selectedID == tab.id ? nextSelection(replacing: tab) : nil
        suppressesAutoPiP = true
        withAnimation(Self.spring) {
            let partner = endSplit(containing: tab)
            if selectedID == tab.id { selectedID = partner ?? fallback?.id }
        }
        suppressesAutoPiP = false
        tab.unload()
        scheduleSave()
    }

    /// Bölünmüş görünümü bitirir; sekmenin eşini döndürür.
    private func endSplit(containing tab: BrowserTab) -> UUID? {
        guard let split, split.contains(tab.id) else { return nil }
        self.split = nil
        return split.leading == tab.id ? split.trailing : split.leading
    }

    /// Kapatılan sekmenin yerine seçilecek komşu: önce açık (yüklü) sekmeler.
    private func nextSelection(replacing tab: BrowserTab, excluding: Set<UUID> = []) -> BrowserTab? {
        let ordered = orderedTabs
        // Bir sayfanın açtığı pencere (giriş, ödeme) kapanınca onu açan sayfaya dönülür.
        if let opener = tab.openerID, !excluding.contains(opener), let tab = ordered.first(where: { $0.id == opener }) { return tab }
        let index = ordered.firstIndex { $0.id == tab.id } ?? 0
        let candidates = ordered.enumerated().filter { $0.element.id != tab.id && !excluding.contains($0.element.id) }
        let loaded = candidates.filter { $0.element.isLoaded }
        let pool = loaded.isEmpty ? candidates : loaded
        return pool.min { abs($0.offset - index) < abs($1.offset - index) }?.element
    }

    func closeSelectedTab() {
        if MiniWindows.shared.closeKeyWindow() { return }
        if let key = NSApp.keyWindow, key.identifier?.rawValue != "MiraMain" {
            key.performClose(nil)
            return
        }
        if peekTab != nil { closePeek(); return }
        // Komut çubuğu açıkken ⌘W arkadaki sekmeyi değil çubuğu kapatır.
        if isPaletteVisible, selectedTab != nil { hidePalette(); return }
        // Birden çok sekme seçiliyken ⌘W hepsini kapatır.
        if markedTabs.count > 1 { closeTabs(markedTabs); return }
        if let selectedTab { close(selectedTab) }
    }

    /// Son kapatılan sekme ya da birlikte kapatılan sekmeler, eski yerlerine geri gelir.
    func reopenClosedTab() {
        if let batch = closedBatches.popLast() {
            reopen(batch, selecting: batch.selectedID ?? batch.tabs.first?.id)
        } else if let entry = archive.first {
            restore(entry)
        }
    }

    var canReopenTab: Bool { !closedBatches.isEmpty || !archive.isEmpty }

    /// ⇧⌘T'nin geri getireceği sekmenin başlığı; birden çoksa sayısı.
    var reopenSubtitle: String? {
        guard let batch = closedBatches.last else { return archive.first?.title }
        return batch.tabs.count > 1 ? "\(batch.tabs.count) tabs" : batch.tabs.first.map { $0.customTitle ?? $0.title }
    }

    /// Bildirimdeki "Undo".
    func undoClosing(_ id: UUID) {
        guard let index = closedBatches.firstIndex(where: { $0.id == id }) else { return }
        let batch = closedBatches.remove(at: index)
        reopen(batch, selecting: batch.selectedID)
    }

    /// Sekmeleri kapatmadan önce yerlerini kaydeder; içeride kapatılanların hepsi tek adımda geri alınır.
    @discardableResult
    private func recordClosing(_ list: [BrowserTab], _ close: () -> Void) -> ClosedBatch? {
        let ids = Set(list.map(\.id))
        let closed: [ClosedTab] = tabs.enumerated().compactMap { index, tab in
            guard ids.contains(tab.id), !tab.isPrivate, let url = tab.displayURL, url.scheme != "about" else { return nil }
            return ClosedTab(
                id: tab.id, url: url, title: tab.pageTitle, customTitle: tab.customTitle, favicon: tab.favicon, spaceID: tab.spaceID, index: index,
                isPinned: tab.isPinned, isFavorite: tab.isFavorite, pinnedURL: tab.pinnedURL,
                folderID: tab.folderID, groupID: tab.groupID, state: tab.restorableState
            )
        }
        let groupIDs = Set(closed.compactMap(\.groupID))
        let batch = ClosedBatch(
            tabs: closed,
            groups: groups.enumerated().filter { groupIDs.contains($0.element.id) }.map { ($0.offset, $0.element) },
            split: split.flatMap { ids.contains($0.leading) || ids.contains($0.trailing) ? $0 : nil },
            selectedID: selectedID.flatMap { id in closed.contains { $0.id == id } ? id : nil }
        )
        isRecordingClose = true
        close()
        isRecordingClose = false
        guard !closed.isEmpty else { return nil }
        closedBatches.append(batch)
        if closedBatches.count > 25 { closedBatches.removeFirst() }
        return batch
    }

    private func reopen(_ batch: ClosedBatch, selecting target: UUID?) {
        let spaceIDs = Set(spaces.map(\.id))
        let folderIDs = Set(folders.map(\.id))
        let open = Set(tabs.map(\.id))
        let returning = batch.groups.filter { saved in
            spaceIDs.contains(saved.group.spaceID) && !groups.contains { $0.id == saved.group.id }
        }
        let groupIDs = Set(groups.map(\.id)).union(returning.map(\.group.id))
        let revived: [(index: Int, tab: BrowserTab)] = batch.tabs.filter { !open.contains($0.id) }.map { closed in
            let tab = BrowserTab(
                id: closed.id, url: closed.url, title: closed.title,
                spaceID: spaceIDs.contains(closed.spaceID) ? closed.spaceID : currentSpaceID,
                isPinned: closed.isPinned, isFavorite: closed.isFavorite, loadImmediately: false, store: self
            )
            tab.adopt(closed)
            tab.folderID = closed.folderID.flatMap { folderIDs.contains($0) ? $0 : nil }
            tab.groupID = closed.groupID.flatMap { groupIDs.contains($0) ? $0 : nil }
            return (closed.index, tab)
        }
        guard !revived.isEmpty else { return }
        if target != nil, peekTab != nil { closePeek() }
        withAnimation(Self.spring) {
            for saved in returning { groups.insert(saved.group, at: min(saved.index, groups.count)) }
            for item in revived { tabs.insert(item.tab, at: min(item.index, tabs.count)) }
            if let pair = batch.split, split == nil,
               let leading = tabs.first(where: { $0.id == pair.leading }), let trailing = tabs.first(where: { $0.id == pair.trailing }),
               leading.isFavorite || trailing.isFavorite || leading.spaceID == trailing.spaceID {
                split = pair
            }
            if toast?.action == .undoClosing(batch.id) { toast = nil }
        }
        revived.forEach { ExtensionManager.shared.didOpen($0.tab) }
        let urls = Set(batch.tabs.map(\.url))
        archive.removeAll { urls.contains($0.url) }
        if let tab = tabs.first(where: { $0.id == target }) { select(tab) }
        scheduleSave()
    }

    // MARK: - Arşiv

    private func addToArchive(_ tab: BrowserTab) { addToArchive([tab]) }

    private func addToArchive(_ list: [BrowserTab]) {
        var entries: [ArchivedTab] = []
        var urls: Set<URL> = []
        // Sonra gelen sekme en üste yazılır.
        for tab in list.reversed() {
            guard !tab.isPrivate, let url = tab.displayURL, ["http", "https"].contains(url.scheme ?? ""),
                  urls.insert(url).inserted else { continue }
            entries.append(ArchivedTab(url: url, title: tab.title, spaceID: tab.spaceID, date: Date()))
        }
        guard !entries.isEmpty else { return }
        archive = Array((entries + archive.filter { !urls.contains($0.url) }).prefix(300))
    }

    func restore(_ entry: ArchivedTab) {
        archive.removeAll { $0.id == entry.id }
        // Bu oturumda kapatıldıysa eski yerine ve gezinme geçmişine kavuşur.
        if let index = closedBatches.lastIndex(where: { $0.tabs.contains { $0.url == entry.url && $0.spaceID == entry.spaceID } }),
           let position = closedBatches[index].tabs.firstIndex(where: { $0.url == entry.url && $0.spaceID == entry.spaceID }) {
            var single = closedBatches[index]
            let closed = closedBatches[index].tabs.remove(at: position)
            single.tabs = [closed]
            if closedBatches[index].tabs.isEmpty { closedBatches.remove(at: index) }
            reopen(single, selecting: closed.id)
            return
        }
        if spaces.contains(where: { $0.id == entry.spaceID }), entry.spaceID != currentSpaceID {
            switchToSpace(entry.spaceID)
        }
        openTab(url: entry.url)
    }

    func removeFromArchive(_ entry: ArchivedTab) {
        withAnimation(Self.snappy) { archive.removeAll { $0.id == entry.id } }
        forgetClosed { $0.url == entry.url }
        scheduleSave()
    }

    func clearArchive() {
        withAnimation(Self.snappy) { archive.removeAll() }
        closedBatches.removeAll()
        scheduleSave()
    }

    /// Geçmiş silindi: aynı zaman aralığında kapatılan sekmelerin adresleri de arşivde kalmaz.
    private func forgetClosedTabs(since: Date?) {
        closedBatches.removeAll()
        archive.removeAll { since.map($0.date.compare) != .orderedAscending }
        scheduleSave()
    }

    private func forgetClosed(where matches: (ClosedTab) -> Bool) {
        for index in closedBatches.indices { closedBatches[index].tabs.removeAll(where: matches) }
        closedBatches.removeAll { $0.tabs.isEmpty }
    }

    /// Bellek Tasarrufu: ayarda belirtilen süredir görünmeyen sekmeleri uyutur.
    private func sleepIdleTabs() {
        let minutes = Preferences.shared.sleepAfterMinutes
        guard minutes > 0 else { return }
        let limit = Date().addingTimeInterval(-Double(minutes) * 60)
        for tab in idleCandidates where tab.lastActive < limit {
            Task { await tab.sleepIfIdle() }
        }
    }

    /// Görünür olmayan, ajanın kullanmadığı yüklü sekmeler.
    private var idleCandidates: [BrowserTab] {
        tabs.filter {
            $0.id != selectedID && !(split?.contains($0.id) ?? false) && $0 !== peekTab
                && $0.id != AIPresence.shared.agentTabID && $0.isLoaded && !$0.isSleeping
        }
    }

    /// Komut çubuğundan: açık olan diğer tüm sekmeleri hemen uyut.
    func sleepOtherTabs() {
        let candidates = idleCandidates
        guard !candidates.isEmpty else {
            showToast("No tabs to put to sleep", icon: "moon.zzz")
            return
        }
        Task {
            for tab in candidates { await tab.sleepIfIdle() }
            let count = candidates.filter(\.isSleeping).count
            showToast(count > 0 ? "\(count) tabs asleep, memory freed" : "Tabs are in use, so none were put to sleep", icon: "moon.zzz")
        }
    }

    /// Arc'taki gibi belirli süredir (varsayılan 12 saat) dokunulmayan "bugün" sekmeleri arşive kaldırılır.
    private func archiveStaleTabs() {
        let hours = Preferences.shared.archiveAfterHours
        guard hours > 0 else { return }
        let limit = Date().addingTimeInterval(-Double(hours) * 60 * 60)
        archiveTabs(tabs.filter { !$0.isLoaded && isStale($0, before: limit) })
        let loaded = tabs.filter { $0.isLoaded && isStale($0, before: limit) }
        guard !loaded.isEmpty else { return }
        Task { @MainActor [weak self] in
            // Yarım kalmış bir form ya da mesaj arşivlenmez; yazılanlar geri getirilemezdi.
            var empty: [BrowserTab] = []
            for tab in loaded where !(await tab.hasTypedText()) { empty.append(tab) }
            guard let self else { return }
            self.archiveTabs(empty.filter { tab in self.tabs.contains { $0 === tab } && self.isStale(tab, before: limit) })
        }
    }

    private func isStale(_ tab: BrowserTab, before limit: Date) -> Bool {
        !tab.isPinned && !tab.isFavorite && tab.lastActive < limit
            && tab.id != selectedID && !(split?.contains(tab.id) ?? false)
            // Arka planda müzik çalan, görüşmede olan, ajanın çalıştığı ya da önizlemede açık sekme arşivlenmez.
            && !(tab.media?.isPlaying ?? false) && !tab.isCapturing && tab.id != nowPlayingID
            && tab.id != AIPresence.shared.agentTabID && tab !== peekTab
    }

    private func archiveTabs(_ stale: [BrowserTab]) {
        guard !stale.isEmpty else { return }
        addToArchive(stale)
        stale.forEach { ExtensionManager.shared.didClose($0) }
        let ids = Set(stale.map(\.id))
        withAnimation(Self.spring) {
            tabs.removeAll { ids.contains($0.id) }
            pruneEmptyGroups()
        }
        stale.forEach { $0.tearDown() }
        scheduleSave()
    }

    /// Aynı sayfayı gösteren bugünkü sekmeler (#bölüm farkı yok sayılır). Her adresten biri kalır:
    /// açık olan, yoksa sabit/favori olan, yoksa en son bakılan.
    var duplicateTabs: [BrowserTab] {
        func key(_ tab: BrowserTab) -> String? {
            guard let url = tab.displayURL, ["http", "https"].contains(url.scheme ?? "") else { return nil }
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.fragment = nil
            components?.scheme = "https"
            if let host = components?.host, host.hasPrefix("www.") { components?.host = String(host.dropFirst(4)) }
            var text = components?.string ?? url.absoluteString
            if text.hasSuffix("/") { text.removeLast() }
            return text
        }
        let groups = Dictionary(grouping: tabs.filter { $0.spaceID == currentSpaceID || $0.isFavorite }) { key($0) ?? $0.id.uuidString }
        return groups.values.flatMap { group -> [BrowserTab] in
            guard group.count > 1 else { return [] }
            let keeper = group.first { $0.id == selectedID }
                ?? group.first { $0.isPinned || $0.isFavorite }
                ?? group.max { $0.lastActive < $1.lastActive }
            // Sabit sekmeler ve favoriler hiçbir zaman kapatılmaz.
            return group.filter { $0.id != keeper?.id && !$0.isPinned && !$0.isFavorite }
        }
    }

    /// Chrome'daki gibi: aynı sayfanın fazladan açık kopyalarını kapatır (kapatılanlar arşivde durur).
    func closeDuplicateTabs() {
        let duplicates = duplicateTabs
        guard !duplicates.isEmpty else {
            showToast("No duplicate tabs", icon: "checkmark.circle")
            return
        }
        let batch = recordClosing(duplicates) {
            leaveSelection(of: duplicates)
            removeTogether(duplicates)
        }
        showToast(duplicates.count == 1 ? "Closed 1 duplicate tab" : "Closed \(duplicates.count) duplicate tabs",
                  icon: "square.on.square.dashed", undoing: batch)
    }

    /// Bu alandaki sabitlenmemiş sekmeleri kapatır (Arc'taki "Temizle").
    func clearTodayTabs() {
        let today = todayTabs
        guard !today.isEmpty else { return }
        let batch = recordClosing(today) {
            leaveSelection(of: today)
            removeTogether(today)
        }
        showToast(today.count == 1 ? "Closed 1 tab" : "Closed \(today.count) tabs", icon: "arrow.down.circle", undoing: batch)
    }

    /// Sürüklenen sabit sekmenin baştaki ev adresi: sürüklerken "bugün" bölümünden geçmek onu unutturmaz.
    private var draggedHome: (tabID: UUID, url: URL)?

    /// Sabitlenen sekmenin döneceği adres. Zaten sabit ya da favori olan sekme, o an başka sayfada olsa da evini korur.
    private func homeURL(of tab: BrowserTab) -> URL? {
        tab.pinnedURL ?? (draggedHome?.tabID == tab.id ? draggedHome?.url : nil) ?? tab.displayURL
    }

    func togglePin(_ tab: BrowserTab) {
        withAnimation(Self.spring) {
            objectWillChange.send()
            if tab.isFavorite {
                tab.isFavorite = false
                tab.isPinned = true
                tab.spaceID = currentSpaceID
            } else {
                tab.isPinned.toggle()
            }
            tab.pinnedURL = tab.isPinned ? homeURL(of: tab) : nil
            if !tab.isPinned { tab.folderID = nil }
            if tab.isPinned { tab.groupID = nil; pruneEmptyGroups() }
        }
        ensureDataStore(for: tab)
        showToast(tab.isPinned ? "Tab pinned" : "Tab unpinned", icon: tab.isPinned ? "pin" : "pin.slash")
        scheduleSave()
    }

    /// Sürükleyip çizginin üstüne/altına bırakınca sekmeyi sabitler ya da sabitlemeyi kaldırır.
    func setPinned(_ tab: BrowserTab, _ pinned: Bool) {
        guard tab.isPinned != pinned || tab.isFavorite || tab.folderID != nil || tab.groupID != nil else { return }
        withAnimation(Self.snappy) {
            objectWillChange.send()
            tab.isFavorite = false
            tab.isPinned = pinned
            tab.folderID = nil
            tab.groupID = nil
            tab.spaceID = currentSpaceID
            tab.pinnedURL = pinned ? homeURL(of: tab) : nil
            pruneEmptyGroups()
            // Bölümün sonuna (sabit) ya da başına (bugün) taşı.
            if let index = tabs.firstIndex(where: { $0.id == tab.id }) {
                tabs.remove(at: index)
                if pinned, let last = tabs.lastIndex(where: { $0.isPinned && !$0.isFavorite && $0.spaceID == currentSpaceID }) {
                    tabs.insert(tab, at: last + 1)
                } else if !pinned, let first = tabs.firstIndex(where: { !$0.isPinned && !$0.isFavorite && $0.spaceID == currentSpaceID }) {
                    tabs.insert(tab, at: first)
                } else {
                    tabs.append(tab)
                }
            }
        }
        ensureDataStore(for: tab)
        scheduleSave()
    }

    func toggleFavorite(_ tab: BrowserTab) {
        withAnimation(Self.spring) {
            objectWillChange.send()
            tab.isFavorite.toggle()
            tab.folderID = nil
            tab.groupID = nil
            if !tab.isFavorite { tab.spaceID = currentSpaceID }
            tab.pinnedURL = tab.isFavorite || tab.isPinned ? homeURL(of: tab) : nil
            pruneEmptyGroups()
        }
        ensureDataStore(for: tab)
        showToast(tab.isFavorite ? "Added to favorites" : "Removed from favorites", icon: tab.isFavorite ? "star" : "star.slash")
        scheduleSave()
    }

    func duplicate(_ tab: BrowserTab) {
        guard let url = tab.displayURL else { return }
        openTab(url: url, after: tab)
    }

    /// Sürükle-bırak: sürüklenen sekme hedefin bölümüne (favori/sabit/bugün) geçer.
    func move(_ dragged: BrowserTab, onto target: BrowserTab) {
        guard dragged.id != target.id,
              let from = tabs.firstIndex(where: { $0.id == dragged.id }),
              let to = tabs.firstIndex(where: { $0.id == target.id }) else { return }
        withAnimation(Self.snappy) {
            if dragged.isFavorite != target.isFavorite || dragged.isPinned != target.isPinned {
                objectWillChange.send()
                dragged.isFavorite = target.isFavorite
                dragged.isPinned = target.isPinned
                dragged.pinnedURL = dragged.isFavorite || dragged.isPinned ? homeURL(of: dragged) : nil
            }
            dragged.folderID = target.folderID
            dragged.groupID = target.groupID
            dragged.spaceID = target.spaceID
            tabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            pruneEmptyGroups()
        }
    }

    /// ⌘1…⌘8 sıradaki sekmeyi, ⌘9 son sekmeyi seçer.
    func selectTab(number: Int) {
        let ordered = orderedTabs
        guard !ordered.isEmpty else { return }
        let index = number == 9 ? ordered.count - 1 : number - 1
        if ordered.indices.contains(index) { select(ordered[index]) }
    }

    func selectAdjacentTab(_ offset: Int) {
        let ordered = orderedTabs
        guard !ordered.isEmpty else { return }
        let current = ordered.firstIndex { $0.id == selectedID } ?? 0
        select(ordered[(current + offset + ordered.count) % ordered.count])
    }

    // MARK: - Alanlar

    func switchToSpace(_ id: UUID) {
        if spaceDraft != nil { withAnimation(Self.spring) { spaceDraft = nil } }
        guard id != currentSpaceID else { return }
        withAnimation(Self.spring) { moveToSpace(id) }
        scheduleSave()
    }

    private func moveToSpace(_ id: UUID) {
        let oldIndex = spaces.firstIndex { $0.id == currentSpaceID } ?? 0
        let newIndex = spaces.firstIndex { $0.id == id } ?? 0
        spaceTransitionEdge = newIndex >= oldIndex ? .trailing : .leading
        currentSpaceID = id

        let spaceTabs = pinnedTabs + todayTabs
        if let remembered = lastSelection[id], spaceTabs.contains(where: { $0.id == remembered }) {
            selectedID = remembered
        } else if let first = spaceTabs.first {
            selectedID = first.id
        } else if selectedTab?.isFavorite != true {
            selectedID = nil
        }
    }

    func selectSpace(number: Int) {
        let index = number - 1
        if spaces.indices.contains(index) { switchToSpace(spaces[index].id) }
    }

    func selectAdjacentSpace(_ offset: Int) {
        guard let index = spaces.firstIndex(where: { $0.id == currentSpaceID }) else { return }
        let next = index + offset
        if spaces.indices.contains(next) { switchToSpace(spaces[next].id) }
    }

    /// Arc'taki gibi kenar çubuğunda "Alan Oluştur" ekranını açar.
    func addSpace() {
        if !isSidebarVisible { toggleSidebar() }
        closeLibrary()
        let usedThemes = Set(spaces.map(\.themeID))
        let theme = SpaceTheme.all.first { !usedThemes.contains($0.id) } ?? SpaceTheme.all[spaces.count % SpaceTheme.all.count]
        let usedIcons = Set(spaces.map(\.icon))
        let icon = Space.icons.first { !usedIcons.contains($0) } ?? Space.icons[0]
        withAnimation(Self.spring) {
            spaceDraft = SpaceDraft(icon: icon, themeID: theme.id)
        }
    }

    func cancelNewSpace() {
        withAnimation(Self.spring) { spaceDraft = nil }
    }

    func createSpaceFromDraft() {
        guard let draft = spaceDraft else { return }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let space = Space(
            name: name.isEmpty ? "Space \(spaces.count + 1)" : name,
            icon: draft.icon,
            themeID: draft.themeID,
            ownProfile: draft.ownProfile ? true : nil
        )
        withAnimation(Self.spring) {
            spaceDraft = nil
            spaces.append(space)
            moveToSpace(space.id)
        }
        scheduleSave()
    }

    func renameSpace(_ id: UUID, to name: String) {
        guard let index = spaces.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        spaces[index].name = name
        scheduleSave()
    }

    func setSpaceIcon(_ icon: String, for id: UUID) {
        guard let index = spaces.firstIndex(where: { $0.id == id }), !icon.isEmpty else { return }
        spaces[index].icon = icon
        scheduleSave()
    }

    func setTheme(_ themeID: String, for id: UUID) {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.45)) { spaces[index].themeID = themeID }
        scheduleSave()
    }

    // MARK: - Bağlantı yönlendirme

    /// Adres hangi alanın kuralına uyuyorsa o alan; birden fazla uyarsa en belirli kural kazanır.
    func routedSpace(for url: URL) -> Space? {
        spaces
            .compactMap { space in space.matchingSite(for: url).map { (space, $0) } }
            .max { $0.1.count < $1.1.count }?.0
    }

    /// Siteyi bu alana yönlendirir; başka bir alanda aynı site varsa oradan kaldırılır (tek sahip).
    func addLinkSite(_ text: String, to id: UUID) {
        guard let site = Space.normalizedSite(text), spaces.contains(where: { $0.id == id }) else { return }
        for index in spaces.indices {
            var sites = spaces[index].linkSites ?? []
            sites.removeAll { $0 == site }
            if spaces[index].id == id { sites.append(site) }
            spaces[index].linkSites = sites.isEmpty ? nil : sites.sorted()
        }
        scheduleSave()
    }

    func removeLinkSite(_ site: String, from id: UUID) {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        var sites = spaces[index].linkSites ?? []
        sites.removeAll { $0 == site }
        spaces[index].linkSites = sites.isEmpty ? nil : sites
        scheduleSave()
    }

    /// Komut çubuğundan: seçili sekmenin sitesi bundan sonra hep bu alanda açılsın (ya da açılmasın).
    func toggleRoutingForCurrentSite() {
        guard let url = selectedTab?.displayURL, let site = Space.normalizedSite(url.host() ?? "") else { return }
        if currentSpace.linkSites?.contains(site) == true {
            removeLinkSite(site, from: currentSpaceID)
            showToast("Links to \(site) open where you are", icon: "arrow.triangle.branch")
        } else {
            addLinkSite(site, to: currentSpaceID)
            showToast("Links to \(site) will open in \(currentSpace.name)", icon: "arrow.triangle.branch")
        }
    }

    func setIcon(_ icon: String, for id: UUID) {
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Self.snappy) { spaces[index].icon = icon }
        scheduleSave()
    }

    // MARK: - Klasörler

    /// Yeni klasör oluşturur; sekme verilirse onu da içine taşır.
    /// Klasör ya da alan adı kenar çubuğunda satırın içinde düzenleniyorsa onun kimliği.
    @Published private(set) var renamingID: UUID?
    /// Yeni oluşturulan klasör: ad boş bırakılırsa varsayılan adla kalır.
    static let newFolderName = "New Folder"

    /// Arc'taki gibi: klasör hemen eklenir ve adı satırın içinde yazılır; ayrı pencere açılmaz.
    func createFolder(with tab: BrowserTab? = nil) {
        if !isSidebarVisible { toggleSidebar() }
        let folder = TabFolder(name: Self.newFolderName, spaceID: currentSpaceID)
        withAnimation(Self.spring) { folders.append(folder) }
        if let tab { moveTab(tab, toFolder: folder.id) }
        scheduleSave()
        renamingID = folder.id
    }

    func beginRenaming(_ id: UUID) {
        if !isSidebarVisible { toggleSidebar() }
        renamingID = id
    }

    /// Satır içi düzenleme bitti: boş ad kabul edilmez, eski ad kalır.
    func commitRename(_ id: UUID, to rawName: String) {
        guard renamingID == id else { return }
        renamingID = nil
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let tab = tabs.first(where: { $0.id == id }) {
            // Boş ad ya da sayfanın kendi başlığı: sekme yeniden sayfanın başlığını izler.
            setName(name.isEmpty || name == tab.pageTitle ? nil : name, of: tab)
            return
        }
        guard !name.isEmpty else { return }
        if let index = folders.firstIndex(where: { $0.id == id }) {
            folders[index].name = name
            scheduleSave()
        } else if let index = groups.firstIndex(where: { $0.id == id }) {
            groups[index].name = name
            scheduleSave()
        } else {
            renameSpace(id, to: name)
        }
    }

    func cancelRename() {
        renamingID = nil
    }

    /// Sekmenin adı satırında yazılır; kapalı klasör ya da grubun içindeyse önce orası açılır. Favorilerin adı görünmez.
    func renameTab(_ tab: BrowserTab) {
        guard !tab.isFavorite, tabs.contains(where: { $0 === tab }) else { return }
        if let folder = folders.first(where: { $0.id == tab.folderID }), !folder.isExpanded { toggleFolder(folder.id) }
        if let group = groups.first(where: { $0.id == tab.groupID }), !group.isExpanded { toggleGroup(group.id) }
        if tab.spaceID != currentSpaceID { switchToSpace(tab.spaceID) }
        beginRenaming(tab.id)
    }

    func setName(_ name: String?, of tab: BrowserTab) {
        guard tab.customTitle != name else { return }
        tab.customTitle = name
        scheduleSave()
    }

    func moveTab(_ tab: BrowserTab, toFolder id: UUID) {
        guard let folder = folders.first(where: { $0.id == id }) else { return }
        withAnimation(Self.snappy) {
            objectWillChange.send()
            tab.pinnedURL = homeURL(of: tab)
            tab.isFavorite = false
            tab.isPinned = true
            tab.spaceID = folder.spaceID
            tab.folderID = id
            tab.groupID = nil
            if let index = folders.firstIndex(where: { $0.id == id }) { folders[index].isExpanded = true }
            pruneEmptyGroups()
        }
        ensureDataStore(for: tab)
        scheduleSave()
    }

    func removeFromFolder(_ tab: BrowserTab) {
        withAnimation(Self.snappy) {
            objectWillChange.send()
            tab.folderID = nil
        }
        scheduleSave()
    }

    func toggleFolder(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Self.spring) { folders[index].isExpanded.toggle() }
        scheduleSave()
    }

    func renameFolder(_ id: UUID) {
        beginRenaming(id)
    }

    /// Klasörü siler; içindeki sekmeler sabit sekme olarak kalır.
    func deleteFolder(_ id: UUID) {
        withAnimation(Self.spring) {
            objectWillChange.send()
            tabs.filter { $0.folderID == id }.forEach { $0.folderID = nil }
            folders.removeAll { $0.id == id }
        }
        scheduleSave()
    }

    func setFolderName(_ id: UUID, to rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Self.snappy) { folders[index].name = name }
        scheduleSave()
    }

    // MARK: - Sekme grupları (Bugün)

    /// Düzenleme öncesi bugünkü sekmelerin düzeni (tek tıkla geri alma için).
    struct TodayLayoutSnapshot {
        let spaceID: UUID
        let groups: [TabGroup]
        let tabOrder: [UUID]
        let tabGroups: [UUID: UUID?]
    }

    func toggleGroup(_ id: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Self.spring) { groups[index].isExpanded.toggle() }
        scheduleSave()
    }

    func renameGroup(_ id: UUID) {
        beginRenaming(id)
    }

    func setGroupName(_ id: UUID, to rawName: String, icon: String? = nil) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Self.snappy) {
            groups[index].name = name
            if let icon, !icon.isEmpty { groups[index].icon = icon }
        }
        scheduleSave()
    }

    func moveTab(_ tab: BrowserTab, toGroup id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        withAnimation(Self.snappy) {
            objectWillChange.send()
            tab.isFavorite = false
            tab.isPinned = false
            tab.folderID = nil
            tab.pinnedURL = nil
            tab.spaceID = group.spaceID
            tab.groupID = id
            if let index = groups.firstIndex(where: { $0.id == id }) { groups[index].isExpanded = true }
            pruneEmptyGroups()
        }
        ensureDataStore(for: tab)
        scheduleSave()
    }

    func removeFromGroup(_ tab: BrowserTab) {
        guard tab.groupID != nil else { return }
        withAnimation(Self.snappy) {
            objectWillChange.send()
            tab.groupID = nil
            pruneEmptyGroups()
        }
        scheduleSave()
    }

    /// Grubu dağıtır; içindeki sekmeler bugünün serbest sekmeleri olarak kalır.
    func ungroup(_ id: UUID) {
        withAnimation(Self.spring) {
            objectWillChange.send()
            tabs.filter { $0.groupID == id }.forEach { $0.groupID = nil }
            groups.removeAll { $0.id == id }
        }
        scheduleSave()
    }

    /// Bugünün sekme grubunu kalıcı sabit sekme klasörüne dönüştürür.
    func pinGroupAsFolder(_ id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        let members = tabs(in: group)
        guard !members.isEmpty else { ungroup(id); return }
        let folder = TabFolder(name: group.name, spaceID: group.spaceID, isExpanded: group.isExpanded)
        withAnimation(Self.spring) {
            objectWillChange.send()
            folders.append(folder)
            for tab in members {
                tab.isFavorite = false
                tab.isPinned = true
                tab.pinnedURL = tab.displayURL
                tab.folderID = folder.id
                tab.groupID = nil
            }
            groups.removeAll { $0.id == id }
        }
        members.forEach(ensureDataStore)
        showToast("“\(folder.name)” is now a pinned folder", icon: "pin")
        scheduleSave()
    }

    /// Gruptaki tüm bugünkü sekmeleri kapatır (arşive eklenir ve sayfalar durdurulur).
    func closeGroup(_ id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        let members = tabs(in: group)
        let batch = recordClosing(members) {
            leaveSelection(of: members)
            removeTogether(members)
            withAnimation(Self.spring) { groups.removeAll { $0.id == id } }
        }
        showToast("Closed \(group.name)", icon: "xmark.square", undoing: batch)
        scheduleSave()
    }

    /// İçinde sekme kalmamış bugünkü grupları temizler.
    func pruneEmptyGroups() {
        let activeIDs = Set(tabs.compactMap { !$0.isFavorite && !$0.isPinned ? $0.groupID : nil })
        groups.removeAll { !activeIDs.contains($0.id) }
    }

    func snapshotTodayLayout(for spaceID: UUID) -> TodayLayoutSnapshot {
        let spaceToday = tabs.filter { !$0.isFavorite && !$0.isPinned && $0.spaceID == spaceID }
        var map: [UUID: UUID?] = [:]
        for tab in spaceToday { map[tab.id] = tab.groupID }
        return TodayLayoutSnapshot(
            spaceID: spaceID,
            groups: groups.filter { $0.spaceID == spaceID },
            tabOrder: spaceToday.map(\.id),
            tabGroups: map
        )
    }

    /// Yapay zekânın (veya site gruplayıcının) önerdiği grupları tek animasyonda uygular.
    /// Yalnızca en az 2 sekme içeren gruplar oluşturulur; tek kalanlar serbest durur.
    @discardableResult
    func applyOrganizedGroups(_ planned: [(name: String, icon: String, tabIDs: [UUID])], in spaceID: UUID) -> Int {
        let eligible = tabs.filter { !$0.isFavorite && !$0.isPinned && $0.spaceID == spaceID && !$0.isPrivate }
        let eligibleByID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })
        var assigned = Set<UUID>()
        var createdGroups: [TabGroup] = []
        var orderedAssigned: [BrowserTab] = []

        for item in planned {
            let uniqueTabs = item.tabIDs.compactMap { id -> BrowserTab? in
                guard !assigned.contains(id), let tab = eligibleByID[id] else { return nil }
                assigned.insert(id)
                return tab
            }
            guard uniqueTabs.count >= 2 else {
                // Tek sekme için grup açma; serbest kalsın.
                uniqueTabs.forEach { assigned.remove($0.id) }
                continue
            }
            let group = TabGroup(name: item.name, icon: item.icon, spaceID: spaceID, isExpanded: true)
            createdGroups.append(group)
            for tab in uniqueTabs {
                tab.groupID = group.id
                orderedAssigned.append(tab)
            }
        }

        guard !createdGroups.isEmpty else { return 0 }
        let leftovers = eligible.filter { !assigned.contains($0.id) }
        leftovers.forEach { $0.groupID = nil }
        let eligibleSet = Set(eligible.map(\.id))

        withAnimation(Self.spring) {
            objectWillChange.send()
            groups.removeAll { $0.spaceID == spaceID }
            groups.append(contentsOf: createdGroups)
            // Bugünkü sekmeleri grup sırasına göre diz, diğer sekmelerin yerini koru.
            let others = tabs.filter { !eligibleSet.contains($0.id) }
            tabs = others + orderedAssigned + leftovers
            pruneEmptyGroups()
        }
        scheduleSave()
        return createdGroups.count
    }

    func restoreTodayLayout(_ snapshot: TodayLayoutSnapshot) {
        let spaceID = snapshot.spaceID
        let currentToday = tabs.filter { !$0.isFavorite && !$0.isPinned && $0.spaceID == spaceID }
        let currentByID = Dictionary(uniqueKeysWithValues: currentToday.map { ($0.id, $0) })
        let todaySet = Set(currentToday.map(\.id))

        withAnimation(Self.spring) {
            objectWillChange.send()
            groups.removeAll { $0.spaceID == spaceID }
            groups.append(contentsOf: snapshot.groups)
            for tab in currentToday {
                if let savedGroup = snapshot.tabGroups[tab.id] {
                    tab.groupID = savedGroup
                } else {
                    tab.groupID = nil
                }
            }
            let restored = snapshot.tabOrder.compactMap { currentByID[$0] }
            let restoredSet = Set(restored.map(\.id))
            let addedLater = currentToday.filter { !restoredSet.contains($0.id) }
            let others = tabs.filter { !todaySet.contains($0.id) }
            tabs = others + addedLater + restored
            pruneEmptyGroups()
        }
        scheduleSave()
    }

    // MARK: - Profiller

    private var dataStores: [UUID: WKWebsiteDataStore] = [:]

    /// Ayrı profilli alanların sekmeleri kendi çerez ve site verisini kullanır; favoriler ortaktır.
    func dataStore(forSpace spaceID: UUID, favorite: Bool) -> WKWebsiteDataStore {
        guard !favorite, spaces.first(where: { $0.id == spaceID })?.isIsolated == true else { return .default() }
        if let cached = dataStores[spaceID] { return cached }
        let dataStore = WKWebsiteDataStore(forIdentifier: spaceID)
        dataStores[spaceID] = dataStore
        return dataStore
    }

    /// Sekmenin alanı veya bölümü değiştiyse doğru profile geçirir.
    func ensureDataStore(for tab: BrowserTab) {
        let expected = dataStore(forSpace: tab.spaceID, favorite: tab.isFavorite).identifier
        if tab.dataStoreIdentifier != expected { tab.rebuildWebView() }
    }

    func setOwnProfile(_ enabled: Bool, for id: UUID) {
        guard let index = spaces.firstIndex(where: { $0.id == id }), spaces[index].isIsolated != enabled else { return }
        spaces[index].ownProfile = enabled
        tabs.filter { $0.spaceID == id }.forEach(ensureDataStore)
        showToast(enabled ? "Space now uses a separate session" : "Space is back on the shared session", icon: "person.crop.circle")
        scheduleSave()
    }

    func moveTab(_ tab: BrowserTab, toSpace id: UUID) {
        // Sıradaki sekme, sekme hâlâ yerindeyken seçilir; yoksa komşusu bilinmediğinden listenin başına atlanırdı.
        leaveSelection(of: [tab])
        withAnimation(Self.spring) {
            objectWillChange.send()
            tab.isFavorite = false
            if !tab.isPinned { tab.pinnedURL = nil }
            tab.folderID = nil
            tab.groupID = nil
            tab.spaceID = id
            pruneEmptyGroups()
        }
        ensureDataStore(for: tab)
        scheduleSave()
    }

    /// Alanı silmeden önce ne olacağını söyler; içi boş alan sorulmadan silinir.
    func confirmDeleteSpace(_ space: Space) {
        let count = tabs.count { !$0.isFavorite && $0.spaceID == space.id }
        guard count > 0 || space.isIsolated else { deleteSpace(space.id); return }
        var effects: [String] = []
        if count > 0 { effects.append("Its \(count == 1 ? "tab closes and moves" : "\(count) tabs close and move") to the Archive in the Library.") }
        if space.isIsolated { effects.append("Its separate session is deleted, so you'll be signed out of the sites you use there.") }
        effects.append("The space and its folders can't be brought back.")
        let alert = NSAlert()
        alert.messageText = "Delete “\(space.name)”?"
        alert.informativeText = effects.joined(separator: " ")
        alert.addButton(withTitle: "Delete Space").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn { deleteSpace(space.id) }
    }

    private func deleteSpace(_ id: UUID) {
        guard spaces.count > 1, let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        if id == currentSpaceID {
            let neighbor = spaces[index == 0 ? 1 : index - 1]
            withAnimation(Self.spring) { moveToSpace(neighbor.id) }
        }
        let removed = tabs.filter { !$0.isFavorite && $0.spaceID == id }
        addToArchive(removed)
        removed.forEach { ExtensionManager.shared.didClose($0) }
        let wasIsolated = spaces[index].isIsolated
        let removedIDs = Set(removed.map(\.id))
        withAnimation(Self.spring) {
            if let split, removedIDs.contains(split.leading) || removedIDs.contains(split.trailing) { self.split = nil }
            tabs.removeAll { removedIDs.contains($0.id) }
            folders.removeAll { $0.spaceID == id }
            groups.removeAll { $0.spaceID == id }
            spaces.remove(at: index)
        }
        if let nowPlayingID, removedIDs.contains(nowPlayingID) { self.nowPlayingID = nil }
        removed.forEach { $0.tearDown() }
        forgetClosed { !$0.isFavorite && $0.spaceID == id }
        if wasIsolated {
            dataStores[id] = nil
            // Sayfalar kapandıktan sonra alanın çerez ve verilerini sil.
            Task {
                try? await Task.sleep(for: .seconds(2))
                try? await WKWebsiteDataStore.remove(forIdentifier: id)
            }
        }
        scheduleSave()
    }

    func updateTitlebar(_ metrics: TitlebarMetrics) {
        if metrics != titlebar { titlebar = metrics }
    }

    // MARK: - Kenar çubuğu ve komut çubuğu

    func toggleSidebar() {
        withAnimation(Self.spring) { isSidebarVisible.toggle() }
    }

    func setSidebarWidth(_ width: CGFloat) {
        sidebarWidth = min(Theme.sidebarMaxWidth, max(Theme.sidebarMinWidth, width.rounded()))
    }

    func toggleLibrary() {
        withAnimation(Self.spring) { isLibraryVisible.toggle() }
        if isLibraryVisible, !isSidebarVisible { toggleSidebar() }
    }

    func showLibrary(_ page: LibraryView.Page) {
        libraryPage = page
        withAnimation(Self.spring) {
            isLibraryVisible = true
            isSidebarVisible = true
        }
    }

    func showBookmarks() {
        showLibrary(.bookmarks)
    }

    // MARK: - Yer imleri

    func toggleBookmark(_ tab: BrowserTab?) {
        guard let tab, let url = tab.displayURL else { return }
        let bookmarks = BookmarkStore.shared
        if let existing = bookmarks.bookmark(for: url) {
            bookmarks.remove(existing)
            showToast("Bookmark removed", icon: "bookmark.slash")
        } else if bookmarks.add(title: tab.title, url: url) != nil {
            showToast("Bookmarked", icon: "bookmark.fill")
        }
    }

    /// Chrome'daki "Paylaş / QR kodu": panel adres çubuğundan açılır.
    func share(_ tab: BrowserTab?) {
        guard tab?.displayURL != nil else { return }
        let wasHidden = !isSidebarVisible
        if wasHidden { toggleSidebar() }
        Task { @MainActor in
            // Kenar çubuğu yeni açıldıysa panel animasyon bitince bağlanır.
            if !isSharePresented { try? await Task.sleep(for: .milliseconds(wasHidden ? 350 : 10)) }
            isSharePresented.toggle()
        }
    }

    /// Safari'deki Okuma Listesi: sayfayı daha sonra okumak için kaydeder.
    func addToReadingList(_ tab: BrowserTab?) {
        guard let tab, let url = tab.displayURL, ["http", "https"].contains(url.scheme ?? "") else { return }
        let title = tab.title
        Task {
            // Makale ise kısa bir özet ve okuma süresi de saklanır.
            let content = await ReaderMode.extract(from: tab)
            let excerpt = content.map { Self.plainExcerpt(from: $0.html) } ?? ""
            let added = ReadingList.shared.add(url: url, title: content?.title ?? title, excerpt: excerpt, minutes: content?.minutes)
            showToast(added ? "Added to Reading List" : "Already in Reading List, moved to the top", icon: "eyeglasses")
        }
    }

    private static func plainExcerpt(from html: String) -> String {
        let text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(180))
    }

    /// Markdown bağlantısı olarak kopyala: [Başlık](adres).
    func copyMarkdownLink(of tab: BrowserTab?) {
        guard let tab, let url = tab.displayURL else { return }
        let title = tab.title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("[\(title)](\(LinkCleaner.forSharing(url).absoluteString))", forType: .string)
        showToast("Markdown link copied", icon: "text.badge.checkmark")
    }

    func toggleShortcuts() {
        if !isShortcutsVisible, isPaletteVisible { hidePalette() }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { isShortcutsVisible.toggle() }
    }

    func beginTabHover(_ tabID: UUID, midY: CGFloat) {
        tabHoverEndTask?.cancel()
        guard draggingTabID == nil, tabID != selectedID else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { tabHover = TabHover(tabID: tabID, midY: midY) }
    }

    /// Fare başka bir sekmeye geçiyorsa kart kapanmadan oraya kayar; bu yüzden kapanış biraz beklenir.
    func endTabHover(_ tabID: UUID) {
        tabHoverEndTask?.cancel()
        tabHoverEndTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, let self, self.tabHover?.tabID == tabID else { return }
            withAnimation(.easeOut(duration: 0.16)) { self.tabHover = nil }
        }
    }

    var isShowingTabHover: Bool { tabHover != nil }

    /// Arc'taki Boost: siteye özel renk, yazı tipi ve CSS düzenleyicisi.
    func toggleBoost(_ tab: BrowserTab?) {
        guard let tab, tab.displayURL?.host() != nil else { return }
        if tab.reader != nil { tab.reader = nil }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
            boostTabID = boostTabID == tab.id ? nil : tab.id
        }
    }

    func closeBoost() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { boostTabID = nil }
    }

    /// Opera ve Brave'deki gece modu: bu sitede karanlık modu aç / kapat.
    func toggleSiteDarkMode(_ tab: BrowserTab?) {
        guard let host = tab?.displayURL?.host() else { return }
        let styles = SiteStyles.shared
        let enabled = !styles.isDark(for: host)
        styles.setDark(enabled, for: host)
        showToast(enabled ? "Dark mode on for this site" : "Dark mode off for this site", icon: enabled ? "moon.fill" : "sun.max")
    }

    /// Arc'taki "Zap": tıklanan öğeyi bu sitede gizle.
    func startZapping(_ tab: BrowserTab?) {
        guard let tab, tab.displayURL != nil else { return }
        if tab.reader != nil { tab.reader = nil }
        SiteStyles.shared.startZapping(in: tab)
    }

    /// Safari'deki Okuyucu: makaleyi sade bir görünümde açar ya da kapatır.
    func toggleReader(_ tab: BrowserTab?) {
        guard let tab, tab.displayURL != nil else { return }
        if tab.reader != nil {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { tab.reader = nil }
            return
        }
        Task {
            guard let content = await ReaderMode.extract(from: tab) else {
                showToast("No article found on this page", icon: "doc.plaintext")
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { tab.reader = content }
        }
    }

    func beginCapture(_ session: CaptureSession) {
        withAnimation(.easeOut(duration: 0.18)) { captureSession = session }
    }

    func endCapture() {
        guard let session = captureSession else { return }
        session.tab.webView.ignoreMouse(false)
        withAnimation(.easeOut(duration: 0.18)) { captureSession = nil }
    }

    /// Safari'nin Web Denetçisi (öğe incele, konsol, ağ).
    func openWebInspector(for tab: BrowserTab?) {
        guard let webView = tab?.webView else { return }
        let key = NSSelectorFromString("_inspector")
        guard webView.responds(to: key), let inspector = webView.perform(key)?.takeUnretainedValue() as? NSObject,
              inspector.responds(to: NSSelectorFromString("show")) else {
            showToast("Right-click the page and choose \"Inspect Element\"", icon: "hammer")
            return
        }
        inspector.perform(NSSelectorFromString("show"))
    }

    func toggleTranslation(_ tab: BrowserTab?) {
        guard let tab else { return }
        let translator = PageTranslator.shared
        switch translator.phase(of: tab) {
        case .translated, .translating: translator.showOriginal(tab)
        case .idle, .failed: translator.translate(tab)
        }
    }

    func openBookmark(_ bookmark: Bookmark, inNewTab: Bool = true) {
        if !inNewTab, let tab = selectedTab {
            tab.load(bookmark.url)
        } else if let open = tabs.first(where: { ($0.spaceID == currentSpaceID || $0.isFavorite) && $0.displayURL == bookmark.url }) {
            select(open)
        } else {
            openTab(url: bookmark.url)
        }
    }

    func importBookmarks(fromChromium source: (name: String, url: URL)) {
        let count = BookmarkStore.shared.importChromium(from: source.url, source: source.name)
        showToast(count > 0 ? "\(source.name): imported \(count) bookmarks" : "\(source.name): no new bookmarks", icon: "square.and.arrow.down")
    }

    @discardableResult
    func importBookmarksFromFile() -> Int? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html]
        panel.message = "Choose a bookmarks file (.html) exported from Safari, Firefox or Chrome"
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let count = BookmarkStore.shared.importHTML(from: url)
        showToast(count > 0 ? "Imported \(count) bookmarks" : "No new bookmarks in the file", icon: "square.and.arrow.down")
        return count
    }

    // MARK: - Arc'tan geçiş

    struct ArcImportSummary: Equatable {
        var spaces = 0
        var folders = 0
        var tabs = 0

        var isEmpty: Bool { spaces == 0 && folders == 0 && tabs == 0 }
        var text: String {
            func count(_ value: Int, _ noun: String) -> String? { value == 0 ? nil : "\(value) \(noun)\(value == 1 ? "" : "s")" }
            return [count(spaces, "space"), count(folders, "folder"), count(tabs, "tab")].compactMap { $0 }.joined(separator: ", ")
        }
    }

    private var isImportingArc = false

    /// Arc'ın alanlarını, klasörlerini, sabit sekmelerini ve favorilerini alır. Arc bu Mac'te yoksa
    /// (ör. başka bir Mac'ten kopyalanan) dosya sorulur. Tekrar çalıştırılırsa yalnızca eksikler eklenir.
    /// Vazgeçilirse ya da dosya okunamazsa nil döner.
    @discardableResult
    func importFromArc() async -> ArcImportSummary? {
        guard !isImportingArc else { return nil }
        isImportingArc = true
        defer { isImportingArc = false }

        var file = ArcImport.defaultFile
        if !ArcImport.isAvailable {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.message = "Arc isn't on this Mac. Choose a StorableSidebar.json copied from ~/Library/Application Support/Arc"
            panel.prompt = "Import"
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            file = url
        }
        let source = file
        let parsed = await Task.detached(priority: .userInitiated) {
            (try? Data(contentsOf: source)).flatMap(ArcImport.init(data:))
        }.value
        guard let parsed else {
            showToast("Couldn't read Arc's sidebar", icon: "exclamationmark.triangle")
            return nil
        }
        let summary = await merge(parsed)
        showToast(summary.isEmpty ? "Everything from Arc is already here" : "From Arc: \(summary.text)", icon: "square.and.arrow.down")
        return summary
    }

    private func merge(_ arc: ArcImport) async -> ArcImportSummary {
        var summary = ArcImportSummary()
        var newSpaces: [Space] = []
        var newFolders: [TabFolder] = []
        var newTabs: [BrowserTab] = []

        /// Sayfalar yüklenmeden, uyuyan sekme olarak eklenir. Çok sekmede arayüz donmasın diye arada sıra verilir.
        func add(_ item: ArcImport.Tab, spaceID: UUID, folderID: UUID? = nil, favorite: Bool = false) async {
            let tab = BrowserTab(url: item.url, title: item.title, spaceID: spaceID, isPinned: !favorite, isFavorite: favorite,
                                 loadImmediately: false, store: self)
            tab.folderID = folderID
            newTabs.append(tab)
            if newTabs.count % 10 == 0 { await Task.yield() }
        }

        var favoriteURLs = Set(favoriteTabs.compactMap { $0.pinnedURL ?? $0.displayURL })
        for item in arc.favorites where favoriteURLs.insert(item.url).inserted {
            await add(item, spaceID: currentSpaceID, favorite: true)
        }

        var claimed = Set<UUID>()
        for source in arc.spaces where !source.tabs.isEmpty {
            // Aynı adlı alan varsa (ikinci içe aktarma) onunla birleşir; Arc'ta aynı adlı iki alan ayrı kalır.
            let space: Space
            if let existing = spaces.first(where: { $0.name == source.name && !claimed.contains($0.id) }) {
                space = existing
            } else {
                space = Space(name: source.name, icon: icon(for: source, taken: spaces + newSpaces),
                              themeID: source.colorHex.map { "custom:" + $0 }
                                  ?? SpaceTheme.all[(spaces.count + newSpaces.count) % SpaceTheme.all.count].id)
                newSpaces.append(space)
            }
            claimed.insert(space.id)

            var folderIDs: [String: UUID] = [:]
            for name in source.folders {
                if let existing = folders.first(where: { $0.spaceID == space.id && $0.name == name }) {
                    folderIDs[name] = existing.id
                } else {
                    let folder = TabFolder(name: name, spaceID: space.id, isExpanded: false)
                    folderIDs[name] = folder.id
                    newFolders.append(folder)
                }
            }
            let present = tabs.filter { $0.isPinned && !$0.isFavorite && $0.spaceID == space.id }
            var known = Set(present.compactMap { $0.pinnedURL ?? $0.displayURL })
            for item in source.tabs where known.insert(item.url).inserted {
                await add(item, spaceID: space.id, folderID: item.folder.flatMap { folderIDs[$0] })
            }
        }

        // Tekrar içe aktarırken kullanıcının sildiği boş klasörler geri gelmesin.
        let filled = Set(newTabs.compactMap(\.folderID))
        newFolders.removeAll { !filled.contains($0.id) }

        // Sekmeler hazırlanırken alan silinmiş olabilir.
        let valid = Set((spaces + newSpaces).map(\.id))
        newTabs.removeAll { !$0.isFavorite && !valid.contains($0.spaceID) }
        newFolders.removeAll { !valid.contains($0.spaceID) }

        summary.spaces = newSpaces.count
        summary.folders = newFolders.count
        summary.tabs = newTabs.count
        guard !summary.isEmpty else { return summary }
        withAnimation(Self.spring) {
            spaces += newSpaces
            folders += newFolders
            tabs += newTabs
        }
        newTabs.forEach { ExtensionManager.shared.didOpen($0) }
        scheduleSave()
        return summary
    }

    private func icon(for source: ArcImport.Space, taken: [Space]) -> String {
        if let emoji = source.emoji, !emoji.isEmpty, emoji.count <= 2 { return emoji }
        if let name = source.iconName?.lowercased(), let match = Space.icons.first(where: { $0 == name || $0 == name + ".fill" }) {
            return match
        }
        let used = Set(taken.map(\.icon))
        return Space.icons.first { !used.contains($0) } ?? Space.icons[0]
    }

    func exportBookmarks() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "Mira Bookmarks.html"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try BookmarkStore.shared.exportHTML(to: url)
            showToast("Bookmarks exported", icon: "square.and.arrow.up")
        } catch {
            showToast("Couldn't export", icon: "exclamationmark.triangle")
        }
    }

    func closeLibrary() {
        guard isLibraryVisible else { return }
        withAnimation(Self.spring) { isLibraryVisible = false }
    }

    // MARK: - Bildirimler

    /// `undoing` verilirse bildirimde "Undo" düğmesi çıkar ve bildirim daha uzun durur.
    func showToast(_ message: String, icon: String, undoing batch: ClosedBatch? = nil) {
        showToast(message, icon: icon, action: batch.map { .undoClosing($0.id) })
    }

    /// `action` verilirse bildirimde düğme çıkar.
    func showToast(_ message: String, icon: String, action: Toast.Action?) {
        withAnimation(Self.snappy) { toast = Toast(message: message, icon: icon, action: action) }
        dismissToast(after: action == nil ? 1.8 : 6)
    }

    /// Sayfa tıklama olmadan pencere açmak istedi.
    func showBlockedPopup(of tab: BrowserTab, host: String) {
        withAnimation(Self.snappy) {
            toast = Toast(message: "Blocked a pop-up from \(SitePermissions.key(host))", icon: "macwindow.badge.plus", action: .allowPopups(tab.id))
        }
        dismissToast(after: 6)
    }

    func perform(_ action: Toast.Action) {
        switch action {
        case .undoClosing(let id): undoClosing(id)
        case .allowPopups(let id):
            tabs.first { $0.id == id }?.allowPopups()
            withAnimation(Self.snappy) { toast = nil }
        case .reveal(let file):
            NSWorkspace.shared.activateFileViewerSelecting([file])
            withAnimation(Self.snappy) { toast = nil }
        }
    }

    /// Fare "Undo" bildiriminin üstündeyken bildirim kaybolmaz.
    func holdToast(_ isHeld: Bool) {
        if isHeld { toastTask?.cancel() } else if toast != nil { dismissToast(after: 2) }
    }

    private func dismissToast(after seconds: Double) {
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }

    func copyLink(of tab: BrowserTab?) {
        guard let url = tab?.displayURL else { return }
        copyLink(url)
    }

    func copyLink(_ url: URL) {
        let shared = LinkCleaner.forSharing(url)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(shared.absoluteString, forType: .string)
        showToast(shared == url ? "Link copied" : "Link copied without trackers", icon: "link")
    }

    // MARK: - Medya

    /// Sekme kapatılırken ya da bellekten atılırken PiP açılmasın.
    private var suppressesAutoPiP = false

    /// Arc'taki gibi: sesli video oynayan sekmeden çıkınca video PiP'e geçer, dönünce yerine oturur.
    private func handlePictureInPicture(leaving previous: BrowserTab?) {
        selectedTab?.exitAutoPictureInPicture()
        guard let previous, !suppressesAutoPiP, Preferences.shared.autoPictureInPicture,
              previous.media?.hasAudibleVideo == true else { return }
        // Bölünmüş görünümde iki sayfa da ekrandaysa gerek yok.
        if let split, split.contains(previous.id), split.contains(selectedID) { return }
        previous.enterPictureInPicture()
    }

    /// PiP penceresindeki "sekmeye dön" düğmesi: sekme seçilir ve Mira öne gelir.
    func returnFromPictureInPicture(to tab: BrowserTab) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        if selectedID != tab.id { select(tab) }
        NSApp.windows.first { $0.identifier?.rawValue == "MiraMain" }?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func tab(for webView: WKWebView) -> BrowserTab? {
        tabs.first { $0.webView === webView }
            ?? (peekTab?.webView === webView ? peekTab : nil)
            ?? MiniWindows.shared.tab(containing: webView)
    }

    var nowPlayingTab: BrowserTab? {
        guard let nowPlayingID else { return nil }
        return tabs.first { $0.id == nowPlayingID }
    }

    /// Mini oynatıcı yalnızca medyanın çaldığı sekme ekranda değilken görünür.
    var isNowPlayingHidden: Bool {
        guard let nowPlayingID else { return true }
        return nowPlayingID == selectedID || (activeSplit.map { $0.leading.id == nowPlayingID || $0.trailing.id == nowPlayingID } ?? false)
    }

    func mediaStarted(in tab: BrowserTab) {
        guard tab !== peekTab, tabs.contains(where: { $0 === tab }) else { return }
        if nowPlayingID != tab.id { withAnimation(Self.spring) { nowPlayingID = tab.id } }
    }

    func mediaChanged(in tab: BrowserTab) {
        if tab.media == nil, nowPlayingID == tab.id {
            withAnimation(Self.spring) { nowPlayingID = nil }
        } else if tab.id == nowPlayingID {
            objectWillChange.send()
        }
    }

    /// Mini oynatıcıyı kapatır ve medyayı duraklatır.
    func dismissNowPlaying() {
        nowPlayingTab?.setMediaPlaying(false)
        withAnimation(Self.spring) { nowPlayingID = nil }
    }

    // MARK: - Dış bağlantılar

    /// Başka bir uygulamadan gelen bağlantı (Mira varsayılan tarayıcıyken).
    func openExternal(_ url: URL) {
        hidePalette()
        closeLibrary()
        if url.isFileURL {
            openTab(url: url)
            NSApp.activate()
            return
        }
        // Yönlendirme kuralı varsa bağlantı o alanda, yeni sekmede açılır.
        if let space = routedSpace(for: url) {
            if space.id != currentSpaceID { switchToSpace(space.id) }
            openTab(url: url)
            NSApp.activate()
            return
        }
        switch Preferences.shared.externalLinkMode {
        case .miniWindow: MiniWindows.shared.open(url, store: self)
        case .newTab: openTab(url: url)
        case .peek: openPeek(url: url)
        }
        NSApp.activate()
    }

    /// ⌘O: bu Mac'teki web sayfası, PDF, görsel ya da metin dosyaları yeni sekmelerde açılır.
    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .webArchive, .pdf, .image, .plainText, .json, .xml, .audiovisualContent]
            + [UTType("public.xhtml")].compactMap { $0 }
        panel.allowsMultipleSelection = true
        panel.message = "Choose files to open in Mira"
        panel.prompt = "Open"
        guard panel.runModal() == .OK else { return }
        hidePalette()
        closeLibrary()
        for (index, url) in panel.urls.enumerated() { openTab(url: url, select: index == panel.urls.count - 1) }
    }

    /// Mini pencereden gelen sekme ana pencerede, bugünün listesinin en üstünde seçilir.
    func adoptTab(_ tab: BrowserTab) {
        tab.spaceID = currentSpaceID
        ensureDataStore(for: tab)
        hidePalette()
        if peekTab != nil { closePeek() }
        withAnimation(Self.spring) {
            tabs.insert(tab, at: 0)
            selectedID = tab.id
        }
        ExtensionManager.shared.didOpen(tab)
        scheduleSave()
    }

    // MARK: - Peek

    func openPeek(url: URL) {
        peekTab?.tearDown()
        let tab = BrowserTab(url: url, spaceID: currentSpaceID, store: self)
        withAnimation(Self.spring) { peekTab = tab }
    }

    func closePeek() {
        guard let tab = peekTab else { return }
        tab.tearDown()
        withAnimation(Self.spring) { peekTab = nil }
    }

    /// Önizlemeyi normal sekmeye çevirir.
    func expandPeek() {
        guard let tab = peekTab else { return }
        tab.spaceID = currentSpaceID
        ensureDataStore(for: tab)
        withAnimation(Self.spring) {
            peekTab = nil
            tabs.insert(tab, at: 0)
            selectedID = tab.id
        }
        ExtensionManager.shared.didOpen(tab)
        scheduleSave()
    }

    func showPalette(editCurrentTab: Bool) {
        if peekTab != nil { closePeek() }
        pendingSplitFromID = nil
        let edits = editCurrentTab && selectedTab != nil
        if isPaletteVisible, paletteEditsCurrentTab == edits { return }
        if captureSession?.tab.isMini == false { endCapture() }
        HistoryStore.shared.prepareSearch()
        discardPrerender()
        paletteSession += 1
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            paletteEditsCurrentTab = edits
            isPaletteVisible = true
        }
    }

    /// Komut çubuğu bölünmüş görünümün ikinci yarısını seçmek için mi açık?
    var isChoosingSplitTab: Bool { pendingSplitFromID != nil }

    /// ⌘T: açıkken yeniden basınca kapanır (Arc gibi). Hiç sekme yokken açık kalır.
    func toggleNewTabPalette() {
        if isPaletteVisible, !paletteEditsCurrentTab, selectedTab != nil {
            hidePalette()
        } else {
            showPalette(editCurrentTab: false)
        }
    }

    func hidePalette() {
        withAnimation(.easeOut(duration: 0.16)) { isPaletteVisible = false }
        pendingSplitFromID = nil
        discardPrerender()
    }

    /// Komut çubuğundan seçilen açık sekme: normalde ona geçilir, bölünmüş görünüm için açıldıysa yanına gelir.
    func openFromPalette(_ tab: BrowserTab) {
        let splits = pendingSplitFromID != nil
        hidePalette()
        if splits { openSplit(with: tab) } else { select(tab) }
    }

    func openFromPalette(_ url: URL) {
        let splitFrom = pendingSplitFromID
        if paletteEditsCurrentTab, let selectedTab {
            discardPrerender()
            selectedTab.load(url)
            hidePalette()
        } else {
            let ready = takePrerender(for: url)
            hidePalette()
            let tab = openTab(url: url, existing: ready)
            if let splitFrom, let source = tabs.first(where: { $0.id == splitFrom }) {
                withAnimation(Self.spring) { split = SplitPair(leading: source.id, trailing: tab.id) }
            }
        }
    }

    // MARK: - Bölünmüş görünüm

    /// Seçili sekmenin yanına yeni bir sekme açar (komut çubuğundan adres sorar).
    func openSplitWithNewTab() {
        guard let selectedTab else { showPalette(editCurrentTab: false); return }
        showPalette(editCurrentTab: false)
        pendingSplitFromID = selectedTab.id
    }

    /// Seçili sekmeyle verilen sekmeyi yan yana gösterir.
    func openSplit(with tab: BrowserTab) {
        guard let current = selectedTab, current.id != tab.id else { return }
        current.loadIfNeeded()
        tab.loadIfNeeded()
        withAnimation(Self.spring) {
            split = SplitPair(leading: current.id, trailing: tab.id)
            selectedID = tab.id
        }
        scheduleSave()
    }

    /// Sayfadaki bir bağlantıyı o sayfanın yanında açar.
    func openInSplit(_ url: URL, beside tab: BrowserTab) {
        if selectedID != tab.id { select(tab) }
        openSplit(with: openTab(url: url, after: tab, select: false))
    }

    /// Sürüklenen sekme web alanının üstündeyken hangi yarıya düşeceği (önizleme için).
    @Published var splitDropSide: SplitSide?
    /// Kenar çubuğundan sürüklenen sekme. Sürükleme sürerken web alanına bırakma katmanı konur.
    /// Başlangıcı, bitişi ve canlı yer değiştirmeyi `SidebarDrag` yönetir.
    @Published var draggingTabID: UUID? {
        didSet {
            // Sürükleme başlarken sekme önizleme kartı kapanır.
            if let draggingTabID, oldValue == nil {
                draggedHome = draggingTab?.pinnedURL.map { (draggingTabID, $0) }
                if markedIDs.contains(draggingTabID) { dragOrder = markedTabs.map(\.id) } else { clearMarks() }
            }
            if draggingTabID == nil { draggedHome = nil }
            if draggingTabID != nil, tabHover != nil { tabHoverEndTask?.cancel(); tabHover = nil }
        }
    }

    var draggingTab: BrowserTab? {
        draggingTabID.flatMap { id in tabs.first { $0.id == id } }
    }

    /// Bu sekme web alanına bırakılınca bölünmüş görünüm açılabilir mi?
    func canDropIntoSplit(_ tab: BrowserTab?) -> Bool {
        guard let tab, let selectedTab else { return false }
        return activeSplit != nil || tab.id != selectedTab.id || splitPartner(for: tab) != nil
    }

    /// Bölünmüş görünümde sürüklenen sekmenin yanına gelecek sayfa. Genelde şu anki sayfa;
    /// açık sekmenin kendisi sürüklenirse en son bakılan diğer sekme (Arc'taki gibi).
    func splitPartner(for tab: BrowserTab) -> BrowserTab? {
        if let selectedTab, selectedTab.id != tab.id { return selectedTab }
        return orderedTabs.filter { $0.id != tab.id }.max { $0.lastActive < $1.lastActive }
    }

    /// Arc'taki gibi: sekme web alanının soluna ya da sağına bırakılınca yan yana açılır.
    /// Bölünmüş görünüm zaten açıksa o taraftaki sayfanın yerini alır.
    func dropTabIntoSplit(_ tab: BrowserTab, side: SplitSide) {
        defer { draggingTabID = nil }
        guard let current = selectedTab else { return }
        let pair: SplitPair
        if let active = activeSplit, let existing = split {
            var leading = active.leading.id, trailing = active.trailing.id
            switch side {
            case .leading:
                if tab.id == trailing { trailing = leading }
                leading = tab.id
            case .trailing:
                if tab.id == leading { leading = trailing }
                trailing = tab.id
            }
            guard leading != trailing else { return }
            pair = SplitPair(leading: leading, trailing: trailing, ratio: existing.ratio)
        } else {
            let partner = tab.id == current.id ? splitPartner(for: tab) : current
            guard let partner, partner.id != tab.id else { return }
            pair = side == .leading
                ? SplitPair(leading: tab.id, trailing: partner.id)
                : SplitPair(leading: partner.id, trailing: tab.id)
        }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
            splitDropSide = nil
            split = pair
            selectedID = tab.id
        }
        tabs.first { $0.id == pair.leading }?.loadIfNeeded()
        tabs.first { $0.id == pair.trailing }?.loadIfNeeded()
        ensureDataStore(for: tab)
        scheduleSave()
    }

    func swapSplit() {
        guard var pair = split else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
            pair = SplitPair(leading: pair.trailing, trailing: pair.leading, ratio: 1 - pair.ratio)
            split = pair
        }
        scheduleSave()
    }

    /// Bölmeyi kapatır; verilen sayfa tüm alanı kaplar.
    func expandSplitPane(_ tab: BrowserTab) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            split = nil
            selectedID = tab.id
        }
        scheduleSave()
    }

    func closeSplit() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { split = nil }
        scheduleSave()
    }

    func setSplitRatio(_ ratio: CGFloat) {
        split?.ratio = min(0.8, max(0.2, ratio))
        scheduleSave()
    }

    /// Komut ana pencereyle ilgiliyse ve önde başka bir pencere varsa ana pencere öne gelir; yoksa sonuç arkada kalırdı.
    func showMainWindow() {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" }), !window.isKeyWindow else { return }
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Sayfada bul

    private var findTask: Task<Void, Never>?

    func showFind() {
        let mini = MiniWindows.shared.keyTab
        guard mini?.displayURL != nil || (mini == nil && selectedTab != nil) else { return }
        // Kutu tek pencerede durur: başka pencerede açıldıysa öncekinin vurgusu kalmasın.
        if isFinding, miniFindTab !== mini || isFindVisible != (mini == nil) { closeFind() }
        withAnimation(Self.snappy) {
            miniFindTab = mini
            isFindVisible = mini == nil
        }
        findFocusToken += 1
        if !findText.isEmpty { find() }
    }

    func closeFind(clearing target: BrowserTab? = nil) {
        findTask?.cancel()
        let searched = target ?? findTarget
        withAnimation(Self.snappy) {
            isFindVisible = false
            miniFindTab = nil
        }
        findResult = nil
        searched?.clearFindSelection()
        // Gizli pencerede aranan metin ana penceredeki kutuda görünmez.
        if searched?.isPrivate == true { findText = "" }
    }

    func find(backwards: Bool = false) {
        findTask?.cancel()
        guard let tab = findTarget, !findText.isEmpty else {
            findResult = nil
            findTarget?.clearFindSelection()
            return
        }
        let text = findText
        findTask = Task { @MainActor [weak self, weak tab] in
            await tab?.find(text, backwards: backwards) { [weak self, weak tab] result in
                guard let self, let tab, self.isFinding, self.findTarget === tab, self.findText == text else { return }
                if self.findResult != result { self.findResult = result }
            }
        }
    }

    /// Bul kutusu açıkken başka sayfaya geçildi: önceki sayfanın sayısı gösterilmez.
    func pageChangedDuringFind() {
        findTask?.cancel()
        if findResult != nil { findResult = nil }
    }

    // MARK: - Reklam engelleyici

    func toggleBlocker() {
        ContentBlocker.shared.isEnabled.toggle()
        isBlockerEnabled = ContentBlocker.shared.isEnabled
        showToast(isBlockerEnabled ? "Ad blocker on" : "Ad blocker off", icon: isBlockerEnabled ? "shield" : "shield.slash")
        blockerSettingsChanged()
        selectedTab?.reload()
    }

    /// Engelleyicinin bir bölümü (reklam, izleyici, çerez, YouTube) açılıp kapandı.
    func setBlockerCategory(_ category: BlockerCategory, _ value: Bool) {
        ContentBlocker.shared.set(category, value)
        objectWillChange.send()
        blockerSettingsChanged()
        if category != .youtube { selectedTab?.reload() }
    }

    /// Kurallar ve betik ayarları tüm açık sayfalara uygulanır.
    func blockerSettingsChanged() {
        let webViews = tabs.map(\.webView) + [peekTab?.webView].compactMap { $0 }
        webViews.forEach { ContentBlocker.shared.apply(to: $0) }
        ContentBlocker.shared.updateScripts(in: webViews)
    }

    // MARK: - Trackpad ile alan değiştirme

    /// Kenar çubuğunun üstünde iki parmakla yatay kaydırma alanlar arasında geçiş yapar.
    func installEventMonitors() {
        installClickMonitor()
        installKeyMonitor()
        guard swipeMonitor == nil else { return }
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.handleSwipe(event) }
            return event
        }
    }

    /// Bölünmüş görünümde tıklanan sayfayı seçili yapar.
    private func installClickMonitor() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                Self.webTab(under: event)?.noteInteraction()
                self?.focusClickedPane(event)
            }
            return event
        }
    }

    /// Esc önizlemeyi kapatır (web sayfası odaktayken de).
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                // ⌘'li tuşlar Mira'nın komutlarıdır, sayfayla etkileşim sayılmaz.
                if !event.isARepeat, !event.modifierFlags.contains(.command) {
                    Self.webTab(containing: event.window?.firstResponder as? NSView)?.noteInteraction()
                }
                if self.handleCaptureKey(event) { return true }
                if self.handleSwitcherKey(event) { return true }
                if self.handleZoomKey(event) { return true }
                // Esc çoklu seçimi bırakır (ad yazılırken ya da çubuk açıkken onlara kalır).
                if event.window?.identifier?.rawValue == "MiraMain", event.keyCode == 53, !self.markedIDs.isEmpty,
                   !self.isPaletteVisible, !self.isFindVisible, self.renamingID == nil, self.draggingTabID == nil {
                    self.clearMarks()
                    return true
                }
                guard event.window?.identifier?.rawValue == "MiraMain",
                      event.keyCode == 53, self.peekTab != nil, !self.isPaletteVisible else { return false }
                self.closePeek()
                return true
            }
            return handled ? nil : event
        }
        // ⌃ bırakılınca ⌃Tab geçişindeki sekmeye geçilir.
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.isSwitcherActive, !event.modifierFlags.contains(.control) else { return }
                self.commitSwitcher()
            }
            return event
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelSwitcher() }
        }
    }

    // MARK: - Son sekmeler (⌃Tab)

    /// Arc'taki gibi en son kullanılan sırayla sekmeler; ⌃ basılıyken Tab ile ilerlenir.
    @Published private(set) var switcherTabs: [BrowserTab] = []
    @Published private(set) var switcherIndex = 0
    /// Hızlı ⌃Tab'da pencere yanıp sönmesin diye panel kısa bir gecikmeyle gösterilir.
    @Published private(set) var isSwitcherPresented = false
    private var switcherTask: Task<Void, Never>?

    var isSwitcherActive: Bool { !switcherTabs.isEmpty }

    /// ⌘+ / ⌘= / ⌘- her klavye düzeninde çalışsın (Türkçe klavyede "=" ve "+" Shift ile yazılır).
    private func handleZoomKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), flags.isDisjoint(with: [.control, .option]),
              let tab = MiniWindows.shared.keyTab ?? selectedTab, let key = event.charactersIgnoringModifiers else { return false }
        switch key {
        case "+", "=": tab.zoom(by: 1)
        case "-" where !flags.contains(.shift): tab.zoom(by: -1)
        case "0" where !flags.contains(.shift): tab.resetZoom()
        default: return false
        }
        return true
    }

    private func handleSwitcherKey(_ event: NSEvent) -> Bool {
        guard event.window?.identifier?.rawValue == "MiraMain" else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 48, flags.contains(.control), MiniWindows.shared.keyTab == nil {
            advanceSwitcher(by: flags.contains(.shift) ? -1 : 1)
            return true
        }
        guard isSwitcherActive else { return false }
        switch event.keyCode {
        case 53: cancelSwitcher()
        case 123: advanceSwitcher(by: -1)
        case 124: advanceSwitcher(by: 1)
        case 36: commitSwitcher()
        default: return false
        }
        return true
    }

    func advanceSwitcher(by offset: Int) {
        if switcherTabs.isEmpty {
            let current = orderedTabs.first { $0.id == selectedID }
            let rest = orderedTabs.filter { $0.id != selectedID }.sorted { $0.lastActive > $1.lastActive }
            let list = Array(((current.map { [$0] } ?? []) + rest).prefix(9))
            guard list.count > 1 else { return }
            switcherTabs = list
            switcherIndex = offset > 0 ? 1 : list.count - 1
            switcherTask?.cancel()
            switcherTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled, let self, self.isSwitcherActive else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { self.isSwitcherPresented = true }
            }
        } else {
            let count = switcherTabs.count
            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                switcherIndex = (switcherIndex + offset + count) % count
            }
        }
    }

    func commitSwitcher(at index: Int? = nil) {
        guard isSwitcherActive else { return }
        let targetIndex = index ?? switcherIndex
        guard switcherTabs.indices.contains(targetIndex) else { closeSwitcher(); return }
        let tab = switcherTabs[targetIndex]
        closeSwitcher()
        if tabs.contains(where: { $0.id == tab.id }), tab.id != selectedID { select(tab) }
    }

    func cancelSwitcher() {
        guard isSwitcherActive else { return }
        closeSwitcher()
    }

    private func closeSwitcher() {
        switcherTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) {
            isSwitcherPresented = false
            switcherTabs = []
        }
    }

    /// Tıklanan yerdeki sayfa (ana pencere, bölünmüş görünüm, önizleme ya da küçük pencere).
    private static func webTab(under event: NSEvent) -> BrowserTab? {
        webTab(containing: event.window?.contentView?.superview?.hitTest(event.locationInWindow))
    }

    private static func webTab(containing view: NSView?) -> BrowserTab? {
        var view = view
        while let current = view, !(current is WKWebView) { view = current.superview }
        return (view as? WKWebView)?.navigationDelegate as? BrowserTab
    }

    private func focusClickedPane(_ event: NSEvent) {
        guard let split, split.contains(selectedID),
              let frameView = event.window?.contentView?.superview,
              var view = frameView.hitTest(event.locationInWindow) else { return }
        while !(view is WKWebView), let parent = view.superview { view = parent }
        guard let webView = view as? WKWebView,
              let tab = tabs.first(where: { $0.webView === webView }),
              split.contains(tab.id), tab.id != selectedID else { return }
        selectedID = tab.id
    }

    private func handleSwipe(_ event: NSEvent) {
        guard event.window?.identifier?.rawValue == "MiraMain",
              isSidebarVisible, spaces.count > 1, event.hasPreciseScrollingDeltas,
              event.locationInWindow.x < sidebarWidth + Theme.panelInset else { return }
        switch event.phase {
        case .began:
            swipeAccumulator = 0
            swipeConsumed = false
        case .changed:
            guard !swipeConsumed, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return }
            swipeAccumulator += event.scrollingDeltaX
            if abs(swipeAccumulator) > 60 {
                selectAdjacentSpace(swipeAccumulator > 0 ? -1 : 1)
                swipeConsumed = true
            }
        case .ended, .cancelled:
            swipeAccumulator = 0
            swipeConsumed = false
        default:
            break
        }
    }

    // MARK: - Oturum kaydı

    private struct SavedTab: Codable {
        var url: URL
        var title: String
        var pinned: Bool
        var favorite: Bool
        var spaceID: UUID
        var pinnedURL: URL?
        var lastActive: Date?
        var folderID: UUID?
        var groupID: UUID?
        var customTitle: String?
    }

    private struct SavedSession: Codable {
        var spaces: [Space]
        var currentSpaceID: UUID
        var tabs: [SavedTab]
        var selectedIndex: Int?
        var sidebarVisible: Bool
        var sidebarWidth: Double?
        var archive: [ArchivedTab]?
        var folders: [TabFolder]?
        var groups: [TabGroup]?
        /// Bölünmüş görünüm: kaydedilen sekme sırasındaki konumları ve oran.
        var split: SavedSplit?
    }

    private struct SavedSplit: Codable {
        var leading: Int
        var trailing: Int
        var ratio: Double
    }

    private static let sessionKey = "mira.session.v2"
    /// Uygulamanın eski adı (Nova) döneminden kalan oturum.
    private static let legacyDomain = "dev.nova.browser"
    private static let legacySessionKey = "nova.session.v2"

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveSession()
        }
    }

    func saveSession() {
        var saved: [SavedTab] = []
        var selectedIndex: Int?
        var savedIndex: [UUID: Int] = [:]
        for tab in tabs {
            guard !tab.isPrivate, let url = tab.displayURL else { continue }
            if tab.id == selectedID { selectedIndex = saved.count }
            savedIndex[tab.id] = saved.count
            saved.append(SavedTab(
                url: url, title: tab.pageTitle, pinned: tab.isPinned, favorite: tab.isFavorite,
                spaceID: tab.spaceID, pinnedURL: tab.pinnedURL, lastActive: tab.lastActive,
                folderID: tab.folderID, groupID: tab.groupID, customTitle: tab.customTitle
            ))
        }
        let session = SavedSession(
            spaces: spaces, currentSpaceID: currentSpaceID, tabs: saved,
            selectedIndex: selectedIndex, sidebarVisible: isSidebarVisible,
            sidebarWidth: Double(sidebarWidth), archive: archive, folders: folders,
            groups: groups,
            split: split.flatMap { pair in
                guard let leading = savedIndex[pair.leading], let trailing = savedIndex[pair.trailing] else { return nil }
                return SavedSplit(leading: leading, trailing: trailing, ratio: Double(pair.ratio))
            }
        )
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: Self.sessionKey)
        }
    }

    private func restoreSession() {
        let stored = UserDefaults.standard.data(forKey: Self.sessionKey)
            ?? UserDefaults(suiteName: Self.legacyDomain)?.data(forKey: Self.legacySessionKey)
        guard let data = stored,
              let session = try? JSONDecoder().decode(SavedSession.self, from: data),
              !session.spaces.isEmpty else { return }

        spaces = session.spaces
        currentSpaceID = session.spaces.contains { $0.id == session.currentSpaceID } ? session.currentSpaceID : session.spaces[0].id
        isSidebarVisible = session.sidebarVisible
        if let width = session.sidebarWidth { setSidebarWidth(CGFloat(width)) }
        archive = session.archive ?? []
        folders = (session.folders ?? []).filter { folder in session.spaces.contains { $0.id == folder.spaceID } }
        groups = (session.groups ?? []).filter { group in session.spaces.contains { $0.id == group.spaceID } }
        let validSpaces = Set(spaces.map(\.id))
        let validGroups = Set(groups.map(\.id))
        tabs = session.tabs.map { saved in
            let tab = BrowserTab(
                url: saved.url, title: saved.title,
                spaceID: validSpaces.contains(saved.spaceID) ? saved.spaceID : currentSpaceID,
                isPinned: saved.pinned, isFavorite: saved.favorite,
                loadImmediately: false, store: self
            )
            if let pinnedURL = saved.pinnedURL { tab.pinnedURL = pinnedURL }
            tab.lastActive = saved.lastActive ?? Date()
            tab.customTitle = saved.customTitle
            tab.folderID = saved.folderID
            if !saved.pinned, !saved.favorite, let groupID = saved.groupID, validGroups.contains(groupID) {
                tab.groupID = groupID
            }
            return tab
        }
        pruneEmptyGroups()
        if let saved = session.split, tabs.indices.contains(saved.leading), tabs.indices.contains(saved.trailing),
           saved.leading != saved.trailing,
           (tabs[saved.leading].spaceID == tabs[saved.trailing].spaceID
               || tabs[saved.leading].isFavorite || tabs[saved.trailing].isFavorite) {
            split = SplitPair(leading: tabs[saved.leading].id, trailing: tabs[saved.trailing].id,
                              ratio: min(0.8, max(0.2, CGFloat(saved.ratio))))
        }
        if let index = session.selectedIndex, tabs.indices.contains(index) {
            selectedID = tabs[index].id
        } else {
            selectedID = orderedTabs.first?.id
        }
        // Bölünmüş görünümdeki diğer sayfa da yüklensin.
        if let split, split.contains(selectedID) {
            tabs.first { $0.id == split.leading }?.loadIfNeeded()
            tabs.first { $0.id == split.trailing }?.loadIfNeeded()
        }
    }
}

struct TitlebarMetrics: Equatable {
    /// Trafik ışıklarının dikey merkezi (pencerenin üstünden).
    var centerY: CGFloat = 14
    /// Yeşil düğmenin sağ kenarı.
    var trailing: CGFloat = 68
    /// Pencere tam ekranda mı?
    var isFullScreen = false
}

struct TabFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var spaceID: UUID
    var isExpanded = true
}

struct TabGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var icon: String = "square.stack.3d.up"
    var spaceID: UUID
    var isExpanded = true
}

struct ArchivedTab: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    var spaceID: UUID
    var date: Date
}

struct Toast: Equatable, Identifiable {
    let id = UUID()
    let message: String
    let icon: String
    /// Bildirimdeki düğme.
    var action: Action?

    enum Action: Equatable {
        /// Kapatılan sekmeleri geri getirir.
        case undoClosing(UUID)
        /// Sekmedeki sitenin açılır pencerelerine izin verir.
        case allowPopups(UUID)
        /// Kaydedilen dosyayı Finder'da gösterir.
        case reveal(URL)

        var title: String {
            switch self {
            case .undoClosing: "Undo"
            case .allowPopups: "Always Allow"
            case .reveal: "Show"
            }
        }
    }
}

enum SplitSide: Equatable {
    case leading, trailing
}

struct SplitPair: Equatable {
    var leading: UUID
    var trailing: UUID
    /// Soldaki sayfanın genişlik oranı.
    var ratio: CGFloat = 0.5

    func contains(_ id: UUID?) -> Bool {
        id == leading || id == trailing
    }
}
