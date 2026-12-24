import AppKit
import Combine
import WebKit

/// Tek bir sekme: kendi WKWebView'ini taşır ve durumunu SwiftUI'a yayınlar.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    /// Kapatılıp geri getirilen sekme eski kimliğini korur; bölünmüş görünüm ve seçim böylece yerine oturur.
    let id: UUID
    /// Sabit sekme kapatılınca bellek boşaltmak için yenisiyle değiştirilir.
    private(set) var webView: WKWebView
    weak var store: BrowserStore?

    /// Sekmenin görünen adı: kullanıcının verdiği ad, yoksa sayfanın başlığı.
    @Published private(set) var title = "New Tab"
    /// Sayfanın kendi başlığı.
    @Published private(set) var pageTitle = "New Tab"
    /// Kullanıcının sekmeye verdiği ad; sayfa değişse de kalır.
    var customTitle: String? { didSet { showTitle() } }
    @Published private(set) var url: URL?
    @Published private(set) var isLoading = false
    /// Sayfa açılamadıysa nedeni; web görünümünün yerine hata ekranı gösterilir.
    @Published private(set) var failure: PageFailure?
    /// Okuma modu açıksa ayıklanan makale.
    @Published var reader: ReaderContent?
    /// Gönderilen formdan yakalanan, kaydedilmeyi bekleyen şifre.
    @Published var pendingPassword: PendingPassword?
    /// Sayfa makaleye benziyor mu (okuma modu düğmesi).
    @Published var isReaderAvailable = false
    /// Bellek tasarrufu için uyutuldu: sayfa bellekten atıldı, tıklayınca yeniden yüklenir.
    @Published private(set) var isSleeping = false
    /// Sekme önizleme kartında gösterilen son görüntü.
    @Published private(set) var thumbnail: NSImage?
    @Published private(set) var progress = 0.0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var favicon: NSImage?
    /// Sayfadaki video/ses durumu; medya yoksa nil.
    @Published private(set) var media: MediaState?
    @Published private(set) var isMuted = false
    /// Kamera/mikrofon isteği; kullanıcı yanıt verene kadar sayfanın üstünde gösterilir.
    @Published private(set) var permissionRequest: PermissionRequest?
    /// Sıradaki istekler; ilki ekrandaki karttır. Aynı isteği yineleyenler aynı kartın yanıtını bekler.
    private var permissionQueue: [(request: PermissionRequest, waiting: [CheckedContinuation<Bool, Never>])] = []
    /// Sayfa iletişim kutuları (alert/confirm/prompt): kısa sürede çok açılırsa susturulabilir.
    private var recentDialogs: [Date] = []
    private var lastExternalPrompt = Date.distantPast
    private var dialogsSuppressed = false
    /// Bu sayfanın tıklama olmadan açmak istediği pencereler (adresi olmayanlar nil).
    @Published private(set) var blockedPopups: [URL?] = []
    private var announcedBlockedPopup = false
    private var lastPopupAt = Date.distantPast
    @Published private(set) var cameraState: WKMediaCaptureState = .none
    @Published private(set) var microphoneState: WKMediaCaptureState = .none
    /// Kamera ya da mikrofon şu an bu sekmede açık mı (susturulmuş olsa bile)?
    var isCapturing: Bool { cameraState != .none || microphoneState != .none }
    private var mediaFrames: [String: FrameMedia] = [:]
    /// PiP açılırken web görünümünü pencerede tutan görünmez yer.
    private var pipHolder: NSView?
    @Published var isPinned: Bool
    /// Favoriler tüm alanlarda görünür.
    @Published var isFavorite: Bool
    var spaceID: UUID
    /// Sabitlenirken açık olan adres; Arc'taki gibi sekme buna geri döndürülebilir.
    var pinnedURL: URL?
    /// Sabit sekmenin bulunduğu klasör.
    var folderID: UUID?
    /// Bugünün sekmelerindeki grubun kimliği.
    var groupID: UUID?
    /// Otomatik arşivleme için son kullanım zamanı.
    var lastActive = Date()
    /// Artınca gizli pencerenin adres kutusu odaklanır (⌘L).
    @Published var addressFocusToken = 0
    /// Mini pencerede açık; ana pencerenin sekme listesinde değil.
    var isMini = false
    /// Gizli pencere sekmesi: geçmiş tutulmaz, çerezler pencere kapanınca silinir.
    var isPrivate = false
    /// Komut çubuğundaki en üst öneri için arka planda önceden yüklenen, henüz listede olmayan sekme.
    /// Bu sürede geçmişe yazılmaz, izin/diyalog/indirme/açılır pencere istekleri sessizce reddedilir.
    var isPrerender = false

    /// Kullanıcının başlattığı gezinme (adres, yer imi, geri, yenile). Sayfa kendisi başka bir yere giderse nil olur.
    private var ownNavigation: WKNavigation?
    /// Başka bir sayfanın açtığı pencere: ilk sayfası gelene kadar içini açan sayfa doldurabilir.
    private var isPopup: Bool
    /// Açılır pencereyi açan sayfanın sitesi; pencerede henüz sayfa yokken indirmeler onun adına sorulur.
    private var openerHost: String?
    /// Pencereyi açan sekme; pencere kapanınca ona dönülür.
    var openerID: UUID?

    /// Oturum geri yüklenirken sekme, seçilene kadar yüklenmez.
    private var pendingURL: URL?
    /// Uyutulan ya da kapatılıp geri getirilen sekmenin geri/ileri geçmişi; sayfa yüklenirken uygulanır.
    private var pendingState: Any?
    private var placeholderTitle: String?
    /// Uyuyan ya da geri getirilen sayfa yükleniyor: yeni başlık gelene kadar sitenin adresi değil eski başlık görünür.
    private var isWaking = false
    private var faviconHost: String?
    private var cancellables: Set<AnyCancellable> = []

    /// Sayfa henüz yüklenmemiş olsa bile gösterilecek adres.
    /// Açılamayan sayfanın adresi de korunur: adres çubuğunda görünür ve oturumla birlikte saklanır.
    var displayURL: URL? { failure?.url ?? pendingURL ?? url }

    /// Sayfa şu an bellekte mi?
    var isLoaded: Bool { pendingURL == nil && url != nil }

    /// Sabit sekme başka bir siteye gittiyse true.
    var isAwayFromPinnedURL: Bool {
        guard let pinnedURL, let current = url, pendingURL == nil else { return false }
        return Self.siteKey(pinnedURL) != Self.siteKey(current)
    }

    private static func siteKey(_ url: URL) -> String {
        SiteIdentity.display(url) ?? ""
    }

    init(
        id: UUID = UUID(),
        url: URL?,
        title: String? = nil,
        spaceID: UUID,
        isPinned: Bool = false,
        isFavorite: Bool = false,
        loadImmediately: Bool = true,
        configuration: WKWebViewConfiguration? = nil,
        store: BrowserStore?
    ) {
        self.id = id
        self.isPinned = isPinned
        self.isFavorite = isFavorite
        self.spaceID = spaceID
        self.store = store
        self.placeholderTitle = title
        isPopup = configuration != nil && url == nil
        webView = WKWebView(
            frame: .zero,
            configuration: configuration ?? BrowserTab.makeConfiguration(
                dataStore: store?.dataStore(forSpace: spaceID, favorite: isFavorite) ?? .default()
            )
        )
        super.init()
        if isPinned || isFavorite { pinnedURL = url }
        setUpWebView(applyBlocker: configuration == nil)

        if let url {
            if loadImmediately {
                load(url)
            } else {
                pendingURL = url
                updateTitle(nil)
                fetchFavicon(from: URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL, host: url.host())
            }
        }
    }

    private func setUpWebView(applyBlocker: Bool) {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        webView.underPageBackgroundColor = .clear
        if applyBlocker { ContentBlocker.shared.apply(to: webView) }
        MediaCenter.shared.install(on: webView.configuration.userContentController)
        bindWebViewState()
    }

    static func makeConfiguration(dataStore: WKWebsiteDataStore) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        // Bazı siteler "Safari" geçmeyen user agent'a eksik sayfa gönderiyor.
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        configuration.preferences.isElementFullscreenEnabled = true
        // Gizli pencerelerde (kalıcı olmayan veri deposu) eklentiler çalıştırılmaz.
        if dataStore.isPersistent {
            configuration.webExtensionController = ExtensionManager.shared.controller
        }
        // macOS'te PiP yalnızca WebKit'in özel bir ayarıyla açılıyor; ayar yoksa atlanır.
        if configuration.preferences.responds(to: NSSelectorFromString("_setAllowsPictureInPictureMediaPlayback:")) {
            configuration.preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
        }
        // Sağ tık menüsündeki "Inspect Element" için.
        if configuration.preferences.responds(to: NSSelectorFromString("_setDeveloperExtrasEnabled:")) {
            configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        }
        // Ekran paylaşımı (getDisplayMedia) da WebKit'te özel bir ayarla açılıyor.
        if configuration.preferences.responds(to: NSSelectorFromString("_setScreenCaptureEnabled:")) {
            configuration.preferences.setValue(true, forKey: "screenCaptureEnabled")
        }
        return configuration
    }

    // MARK: - Gezinme

    func load(_ url: URL) {
        pendingURL = nil
        pendingState = nil
        isSleeping = false
        isWaking = false
        // Aynı adres yeniden deneniyorsa hata ekranı sonuç belli olana kadar yerinde kalır.
        if let failure, failure.url != url { self.failure = nil }
        restoreDownloads()
        track(webView.load(URLRequest(url: url)))
    }

    private func track(_ navigation: WKNavigation?) {
        ownNavigation = navigation
        refreshURL()
    }

    /// Kullanıcının gittiği adres hemen görünür. Sayfanın kendi başlattığı gezinmede ise hedef yanıt verene kadar
    /// ekrandaki sayfanın adresi kalır: yoksa bir sayfa, yanıt vermeyen bir sitenin adresi altında kendi içeriğini gösterebilirdi.
    private var shownURL: URL? {
        if ownNavigation != nil { return webView.url }
        return webView.committedURL ?? (isPopup ? nil : webView.url)
    }

    private func refreshURL() {
        let next = shownURL
        if url != next { url = next }
        updateTitle(webView.title)
    }

    private func fail(_ failure: PageFailure) {
        self.failure = failure
        isWaking = false
        reader = nil
        cancelPermissionRequest()
        updateTitle(webView.title)
        store?.scheduleSave()
    }

    /// Hata ekranı kapanır, altındaki son açılan sayfa görünür.
    func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        updateTitle(webView.title)
    }

    /// Önceden yüklenen sekme listeye alındı: yükleme bittiyse geçmişe ve eklentilere şimdi bildirilir.
    func finishPrerender() {
        guard isPrerender else { return }
        isPrerender = false
        if needsSignIn {
            // Arka planda parola sorulamadı; sayfa artık önde, yeniden istenir.
            needsSignIn = false
            reload()
            return
        }
        guard !webView.isLoading, let url = webView.committedURL else { return }
        if !isPrivate { HistoryStore.shared.record(url: url, title: webView.title ?? "") }
        ExtensionManager.shared.didChange(self, [.loading, .title, .URL])
        PageTranslator.shared.pageDidLoad(self)
        ReaderMode.checkAvailability(of: self)
        ReadingList.shared.markRead(url: url)
    }

    func loadIfNeeded() {
        guard let target = pendingURL else { return }
        guard let state = pendingState else { load(target); isWaking = true; return }
        pendingURL = nil
        pendingState = nil
        isSleeping = false
        isWaking = true
        webView.interactionState = state
        // Durum geri yüklenemediyse sayfa adresinden açılır.
        if webView.url == nil { load(target); isWaking = true }
    }

    /// Geri/ileri geçmişi ve kaydırma yeri. Açılamayan sayfada son açılan sayfaya ait olduğundan verilmez.
    var restorableState: Any? {
        if pendingURL != nil { return pendingState }
        return failure == nil && webView.url != nil && !isPrivate ? webView.interactionState : nil
    }

    /// Kapatılmış sekmenin bilgileri; sayfa seçilince yüklenir.
    func adopt(_ closed: ClosedTab) {
        pinnedURL = closed.pinnedURL
        customTitle = closed.customTitle
        pendingState = closed.state
        if favicon == nil { favicon = closed.favicon }
    }

    /// Arc'ta sabit sekmeyi kapatmak gibi: sekme listede kalır, sayfa bellekten atılır.
    private var lastProcessCrashAt: Date?
    /// Önceden yüklenirken sunucu parola istedi.
    private var needsSignIn = false

    /// Kapatılan sekme: ses, görüntü, izin isteği, kamera/mikrofon ve PiP hemen durur; kapanma animasyonu
    /// bitince sayfa boşaltılır. Sekmeye bir yerde hâlâ başvuru kalsa bile kaynak sızdırmaz.
    func tearDown() {
        cancelPermissionRequest()
        stopCapture()
        ReadAloud.shared.stop(ifReading: self)
        PageTranslator.shared.forget(self)
        PiPController.shared.close(tab: self, pause: true, animated: false)
        releasePictureInPictureHolder()
        cancellables.removeAll()
        let webView = webView
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.pauseAllMediaPlayback { }
        webView.closeAllMediaPresentations { }
        thumbnail = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard webView.superview == nil || webView.window == nil else { return }
            webView.loadHTMLString("", baseURL: nil)
        }
    }

    func unload(resetToPinnedURL: Bool = true) {
        let target = resetToPinnedURL ? (pinnedURL ?? displayURL) : (displayURL ?? pinnedURL)
        guard let target, isLoaded else { return }
        placeholderTitle = pageTitle
        let state = resetToPinnedURL ? nil : restorableState
        replaceWebView()
        pendingURL = target
        pendingState = state
        updateTitle(nil)
    }

    /// Sayfanın küçük görüntüsünü alır (yalnızca sayfa ekrandayken çalışır).
    func captureThumbnail() {
        guard webView.window != nil, isLoaded, !isPrivate, webView.bounds.width > 50 else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 560
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            MainActor.assumeIsolated {
                if let image { self?.thumbnail = image }
            }
        }
    }

    /// Chrome'daki Bellek Tasarrufu: uzun süredir bakılmayan sekme bellekten atılır.
    /// Medya oynatan, kamera/mikrofon kullanan ya da formuna yazı girilmiş sekmeler uyutulmaz.
    func sleepIfIdle() async {
        guard isLoaded, !isSleeping, !isCapturing, !(media?.isPlaying ?? false), !isPrivate, reader == nil,
              !PiPController.shared.isShowing(self) else { return }
        let hasEdits = await hasTypedText()
        // Bekleme sırasında sekme yeniden açılmış, bölünmüş görünüme girmiş veya medya başlamış olabilir.
        guard !hasEdits, isLoaded, !isCapturing, !(media?.isPlaying ?? false), reader == nil,
              !PiPController.shared.isShowing(self),
              store?.selectedID != id,
              !(store?.activeSplit.map { $0.leading.id == id || $0.trailing.id == id } ?? false),
              AIPresence.shared.agentTabID != id else { return }
        unload(resetToPinnedURL: false)
        isSleeping = true
    }

    /// Sayfada gönderilmemiş bir yazı var mı? Sayfa yanıt vermiyorsa var sayılır.
    func hasTypedText() async -> Bool {
        let js = """
        return [...document.querySelectorAll('input:not([type=hidden]):not([type=search]):not([type=checkbox]):not([type=radio]), textarea, [contenteditable=""], [contenteditable=true]')]
          .some(el => el.isContentEditable ? (el.innerText || '').trim().length > 0 && el !== document.body : (el.value || '') !== (el.defaultValue || ''));
        """
        return (try? await webView.callAsyncJavaScript(js, contentWorld: .defaultClient)) as? Bool ?? true
    }

    /// Sekmenin veri deposu (profil) değişti: sayfa yeni depoyla yeniden açılır.
    func rebuildWebView() {
        let wasLoaded = isLoaded
        guard let target = displayURL else { replaceWebView(); return }
        placeholderTitle = title
        replaceWebView()
        if wasLoaded {
            load(target)
        } else {
            pendingURL = target
            updateTitle(nil)
        }
    }

    var dataStoreIdentifier: UUID? { webView.configuration.websiteDataStore.identifier }

    private func replaceWebView() {
        cancelPermissionRequest()
        stopCapture()
        ReadAloud.shared.stop(ifReading: self)
        PageTranslator.shared.forget(self)
        PiPController.shared.close(tab: self, pause: true, animated: false)
        releasePictureInPictureHolder()
        reader = nil
        pendingPassword = nil
        failure = nil
        finder.reset()
        let old = webView
        old.stopLoading()
        old.pauseAllMediaPlayback { }
        old.closeAllMediaPresentations { }
        old.navigationDelegate = nil
        old.uiDelegate = nil
        old.removeFromSuperview()
        old.loadHTMLString("", baseURL: nil)
        resetMedia()
        ownNavigation = nil
        isPopup = false
        objectWillChange.send()
        let dataStore = isPrivate ? .nonPersistent() : (store?.dataStore(forSpace: spaceID, favorite: isFavorite) ?? .default())
        webView = WKWebView(frame: .zero, configuration: BrowserTab.makeConfiguration(dataStore: dataStore))
        setUpWebView(applyBlocker: true)
        isLoading = false
        progress = 0
        canGoBack = false
        canGoForward = false
    }

    // MARK: - Medya

    func updateMedia(frameID: String, _ frame: FrameMedia) {
        let wasAudible = media?.isAudible ?? false
        if frame.hasMedia || frame.isPlaying {
            mediaFrames[frameID] = frame
        } else {
            mediaFrames[frameID] = nil
        }
        // Sessize alınmış sekmede yeni başlayan ses de kısılsın.
        if isMuted, frame.isAudible { MediaCenter.run("setMuted(true)", in: frame.frame, of: webView) }
        recomputeMedia()
        if !wasAudible, media?.isAudible == true { store?.mediaStarted(in: self) }
    }

    private func recomputeMedia() {
        let frames = Array(mediaFrames.values)
        let primaryFrame = frames.first(where: { $0.hasAudibleVideo }) ?? frames.first(where: { $0.isPlaying }) ?? frames.first
        let newValue: MediaState? = frames.isEmpty ? nil : MediaState(
            isPlaying: frames.contains { $0.isPlaying },
            isAudible: frames.contains { $0.isAudible },
            hasAudibleVideo: frames.contains { $0.hasAudibleVideo },
            isPictureInPicture: PiPController.shared.isShowing(self) || frames.contains { $0.isPictureInPicture },
            currentTime: primaryFrame?.currentTime ?? 0,
            duration: primaryFrame?.duration ?? 0,
            title: frames.lazy.compactMap(\.title).first,
            artist: frames.lazy.compactMap(\.artist).first,
            artworkURL: frames.lazy.compactMap(\.artworkURL).first
        )
        let wasInPiP = media?.isPictureInPicture ?? false
        if newValue != media {
            media = newValue
            store?.mediaChanged(in: self)
        }
        if wasInPiP, newValue?.isPictureInPicture != true {
            releasePictureInPictureHolder()
        }
    }

    private func resetMedia() {
        mediaFrames.removeAll()
        recomputeMedia()
    }

    func setMediaPlaying(_ play: Bool) {
        for frame in mediaFrames.values {
            MediaCenter.run(play ? "play()" : "pause()", in: frame.frame, of: webView)
        }
    }

    /// Sekmeden ayrılırken sesli oynayan videoyu Mira'nın kendi yüzen cam PiP penceresine alır.
    /// Ana çerçevedeki videolarda (YouTube, Twitch, Vimeo…) tam etkileşimli timeline ve butonlar
    /// içeren özel PiP penceresi açılır; çapraz kökenli iframe videolarında yerel PiP'e düşülür.
    func enterPictureInPicture() {
        let frames = mediaFrames.values.filter { $0.hasAudibleVideo && !$0.isPictureInPicture }
        guard !frames.isEmpty else { return }
        if frames.contains(where: { $0.frame.isMainFrame }), let store {
            PiPController.shared.open(tab: self, store: store)
            return
        }
        holdInWindowForPictureInPicture()
        for frame in frames {
            MediaCenter.run("enterPiP()", in: frame.frame, of: webView)
        }
    }

    /// Sekme değişince SwiftUI web görünümünü pencereden çıkarıyor; WebKit pencereden kopan
    /// WKWebView'de PiP düğmelerini ve timeline çubuğunu durduruyor.
    /// Görünüm, ekran dışına (-4000) atılmak yerine pencere içindeki gerçek kart konumunda
    /// (SwiftUI içeriğinin hemen arkasında) tutulur; böylece PiP'e küçülme ve geri büyüme
    /// animasyonları ışınlanmadan tam kart konumundan akıcı şekilde oynar ve timeline aktif kalır.
    private func holdInWindowForPictureInPicture() {
        guard let content = webView.window?.contentView ?? NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" })?.contentView else { return }
        let targetFrame: NSRect
        if webView.superview != nil, webView.bounds.width > 50, webView.bounds.height > 50 {
            targetFrame = webView.convert(webView.bounds, to: content)
        } else {
            let lead = Theme.sidebarWidth + Theme.cardInset
            targetFrame = NSRect(
                x: lead,
                y: Theme.cardInset,
                width: max(480, content.bounds.width - lead - Theme.cardInset),
                height: max(320, content.bounds.height - Theme.cardInset * 2)
            )
        }
        if let existing = pipHolder, webView.superview === existing {
            existing.frame = targetFrame
            webView.frame = existing.bounds
            return
        }
        pipHolder?.removeFromSuperview()
        let holder = NSView(frame: targetFrame)
        holder.autoresizingMask = [.width, .height]
        if let bottom = content.subviews.first {
            content.addSubview(holder, positioned: .below, relativeTo: bottom)
        } else {
            content.addSubview(holder)
        }
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.width, .height]
        webView.frame = holder.bounds
        holder.addSubview(webView)
        pipHolder = holder
        // 3 saniye içinde PiP gerçekten açılmadıysa (site engellediyse vb.) tutucu serbest bırakılır.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak holder] in
            guard let self, let holder, self.pipHolder === holder else { return }
            guard self.media?.isPictureInPicture != true else { return }
            self.releasePictureInPictureHolder()
        }
    }

    func releasePictureInPictureHolder() {
        guard let holder = pipHolder else { return }
        if webView.superview === holder { webView.removeFromSuperview() }
        holder.removeFromSuperview()
        pipHolder = nil
    }

    /// Sekmeye dönünce Mira'nın açtığı PiP'i kapatır; video sayfadaki yerine anında oturur.
    func exitAutoPictureInPicture() {
        if PiPController.shared.isShowing(self) {
            PiPController.shared.close(tab: self, pause: false)
            return
        }
        let hasPiP = mediaFrames.values.contains { $0.isPictureInPicture }
        guard hasPiP else {
            if let holder = pipHolder, webView.superview !== holder { releasePictureInPictureHolder() }
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for frame in self.mediaFrames.values where frame.isPictureInPicture {
                MediaCenter.run("exitPiP()", in: frame.frame, of: self.webView)
            }
            if let holder = self.pipHolder, self.webView.superview !== holder {
                holder.removeFromSuperview()
                self.pipHolder = nil
            }
        }
    }

    /// Mini oynatıcıdaki PiP düğmesi: videoyu Mira PiP penceresine alır veya kapatır.
    func togglePictureInPicture() {
        if PiPController.shared.isShowing(self) {
            PiPController.shared.close(tab: self, pause: false)
            return
        }
        if let store, mediaFrames.values.contains(where: { $0.frame.isMainFrame && ($0.hasAudibleVideo || $0.hasMedia) }) {
            PiPController.shared.open(tab: self, store: store)
            return
        }
        if media?.isPictureInPicture == true {
            for frame in mediaFrames.values where frame.isPictureInPicture {
                MediaCenter.run("exitPiP()", in: frame.frame, of: webView)
            }
        } else {
            enterPictureInPicture()
        }
    }

    /// Medyayı verilen saniye kadar ileri/geri sarar.
    func seekMedia(by seconds: Double) {
        if mediaFrames.isEmpty {
            MediaCenter.run("seek(\(seconds))", in: nil, of: webView)
            return
        }
        for frame in mediaFrames.values {
            MediaCenter.run("seek(\(seconds))", in: frame.frame, of: webView)
        }
    }

    /// Medyayı doğrudan belirli bir saniyeye (timeline sürükleme) atlatır.
    func seekMedia(to seconds: Double) {
        if mediaFrames.isEmpty {
            MediaCenter.run("seekTo(\(seconds))", in: nil, of: webView)
            return
        }
        for frame in mediaFrames.values {
            MediaCenter.run("seekTo(\(seconds))", in: frame.frame, of: webView)
        }
    }

    func toggleMediaPlaying() { setMediaPlaying(!(media?.isPlaying ?? false)) }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        // Ana çerçeve her zaman, medya bildiren iframe'ler de ayrıca.
        MediaCenter.run("setMuted(\(muted))", in: nil, of: webView)
        for frame in mediaFrames.values where !frame.frame.isMainFrame {
            MediaCenter.run("setMuted(\(muted))", in: frame.frame, of: webView)
        }
        store?.mediaChanged(in: self)
    }

    func returnToPinnedURL() {
        if let pinnedURL { load(pinnedURL) }
    }

    /// Hata ekranının altında önceki sayfa hâlâ duruyor; "geri" yalnızca ekranı kapatır.
    private var hidesPageUnderFailure: Bool { failure != nil && failure?.kind != .crashed && url != nil }
    var canStepBack: Bool { canGoBack || hidesPageUnderFailure }

    func goBack() {
        if hidesPageUnderFailure { dismissFailure() } else { track(webView.goBack()) }
    }

    func goForward() { track(webView.goForward()) }

    func reload() {
        restoreDownloads()
        if let failure, failure.kind != .crashed { load(failure.url) } else { track(webView.reload()) }
    }

    /// Önbelleği atlayarak yeniler: site eski dosyaları göstermekte ısrar ederse.
    func reloadIgnoringCache() {
        restoreDownloads()
        if let failure, failure.kind != .crashed { load(failure.url) } else { track(webView.reloadFromOrigin()) }
    }

    func stopLoading() {
        let target = webView.url
        webView.stopLoading()
        guard failure == nil, let target else { return }
        // Yeni sekmede ilk sayfa durdurulursa geriye adressiz boş bir sekme kalmasın.
        // WebKit durduğunu hemen değil, kısa süre sonra bildiriyor.
        Task { @MainActor [weak self] in
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.failure == nil, self.pendingURL == nil else { return }
                if !self.webView.isLoading {
                    if self.webView.url == nil { self.fail(PageFailure(url: target, kind: .stopped)) }
                    return
                }
            }
        }
    }

    struct HistoryStep {
        let title: String
        let url: URL
        let go: () -> Void
    }

    /// Geri/ileri düğmesine basılı tutunca açılan liste; en yakın sayfa en üstte.
    func historySteps(back: Bool) -> [HistoryStep] {
        let list = webView.backForwardList
        var steps: [HistoryStep] = (back ? list.backList.reversed() : list.forwardList).prefix(15).map { item in
            HistoryStep(title: Self.title(of: item), url: item.url) { [weak self] in self?.track(self?.webView.go(to: item)) }
        }
        if back, hidesPageUnderFailure, let current = list.currentItem {
            steps.insert(HistoryStep(title: Self.title(of: current), url: current.url) { [weak self] in self?.dismissFailure() }, at: 0)
        }
        return steps
    }

    private static func title(of item: WKBackForwardListItem) -> String {
        if let title = item.title, !title.isEmpty { return title }
        return item.url.host() ?? item.url.absoluteString
    }

    // MARK: - Sayfada bul

    private let finder = PageFinder()

    func find(_ text: String, backwards: Bool, onResult: @escaping (FindResult) -> Void) async {
        await finder.find(text, backwards: backwards, in: webView, onResult: onResult)
    }

    /// Sarı bulma vurgusunu ve seçimi kaldırır.
    func clearFindSelection() { finder.clear(in: webView) }

    /// Safari'deki gibi belirli adımlarla yakınlaştırır; seçim siteye göre hatırlanır.
    func zoom(by delta: CGFloat) {
        let current = webView.pageZoom
        let next = delta > 0
            ? SiteZoom.steps.first { $0 > current + 0.001 } ?? SiteZoom.steps.last!
            : SiteZoom.steps.last { $0 < current - 0.001 } ?? SiteZoom.steps.first!
        setZoom(next)
    }

    func resetZoom() { setZoom(1) }

    private func setZoom(_ value: CGFloat) {
        webView.pageZoom = value
        if !isPrivate { SiteZoom.set(value, for: webView.committedURL?.host()) }
        let icon = value > 1 ? "plus.magnifyingglass" : value < 1 ? "minus.magnifyingglass" : "magnifyingglass"
        store?.showToast("Zoom \(Int((value * 100).rounded()))%", icon: icon)
    }

    /// Yeni sayfaya geçince o sitenin kayıtlı yakınlaştırması uygulanır.
    private func applySiteZoom() {
        let zoom = SiteZoom.value(for: webView.committedURL?.host())
        if abs(webView.pageZoom - zoom) > 0.001 { webView.pageZoom = zoom }
    }

    /// ⌘P: sayfa genişliğe sığdırılarak yazdırılır (PDF olarak kaydetme de buradan).
    func printPage() {
        guard let window = webView.window else { return }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = false
        info.jobDisposition = .spool
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.jobTitle = title.isEmpty ? (webView.committedURL?.host() ?? "Mira") : title
        // WKWebView'in yazdırma görünümü boyutsuz gelirse sayfalar boş çıkar.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: - Durum

    private func bindWebViewState() {
        cancellables.removeAll()
        // Her yayın bu sekmeyi gösteren görünümleri (kenar çubuğu satırı, sayfa kartı) yeniden çizdirir;
        // bu yüzden yalnızca değer gerçekten değişince yayınlanır.
        webView.publisher(for: \.title).removeDuplicates()
            .sink { [weak self] in self?.updateTitle($0) }.store(in: &cancellables)
        webView.publisher(for: \.url).removeDuplicates()
            .sink { [weak self] _ in self?.refreshURL() }.store(in: &cancellables)
        webView.publisher(for: \.isLoading).removeDuplicates()
            .sink { [weak self] in if self?.isLoading != $0 { self?.isLoading = $0 } }.store(in: &cancellables)
        // İlerleme çubuğu için %5'lik adımlar yeterli; WebKit yükleme sırasında bu değeri çok sık bildirir.
        webView.publisher(for: \.estimatedProgress)
            .map { ($0 * 20).rounded() / 20 }
            .removeDuplicates()
            .sink { [weak self] in if self?.progress != $0 { self?.progress = $0 } }.store(in: &cancellables)
        webView.publisher(for: \.canGoBack).removeDuplicates()
            .sink { [weak self] in if self?.canGoBack != $0 { self?.canGoBack = $0 } }.store(in: &cancellables)
        webView.publisher(for: \.canGoForward).removeDuplicates()
            .sink { [weak self] in if self?.canGoForward != $0 { self?.canGoForward = $0 } }.store(in: &cancellables)
        webView.publisher(for: \.cameraCaptureState).removeDuplicates()
            .sink { [weak self] in if self?.cameraState != $0 { self?.cameraState = $0 } }.store(in: &cancellables)
        webView.publisher(for: \.microphoneCaptureState).removeDuplicates()
            .sink { [weak self] in if self?.microphoneState != $0 { self?.microphoneState = $0 } }.store(in: &cancellables)
    }

    // MARK: - Kamera ve mikrofon

    /// Kullanıcının izin kartındaki kararı; `remember` ise (gizli pencere dışında) site için saklanır.
    func resolvePermission(_ allowed: Bool, remember: Bool) {
        guard let entry = permissionQueue.first else { return }
        let request = entry.request
        if !isPrivate && remember && request.canRemember {
            SitePermissions.shared.set(allowed, for: request.host, devices: request.devices)
        }
        if request.devices == [.downloads] { downloadAnswer = (request.host, allowed) }
        permissionQueue.removeFirst()
        entry.waiting.forEach { $0.resume(returning: allowed) }
        // Az önceki karar sıradaki isteği de kapsıyorsa bir daha sorulmaz.
        while let next = permissionQueue.first,
              let saved = SitePermissions.shared.decision(for: next.request.host, devices: next.request.devices) {
            permissionQueue.removeFirst()
            next.waiting.forEach { $0.resume(returning: saved) }
        }
        permissionRequest = permissionQueue.first?.request
    }

    /// Sekme kapanınca ya da sayfa değişince bekleyen isteklerin hepsi reddedilir.
    func cancelPermissionRequest() {
        guard !permissionQueue.isEmpty else { return }
        let waiting = permissionQueue.flatMap(\.waiting)
        permissionQueue = []
        permissionRequest = nil
        waiting.forEach { $0.resume(returning: false) }
    }

    // MARK: - Tıklama olmadan başlayan indirmeler

    /// Sorulmadan başlayabilecek indirme sayısı. Sayfanın bir hakkı vardır; her tıklama ya da tuş bir hak daha verir.
    /// Sayfa kendini yenileyerek ya da başka adrese geçerek hak kazanamaz.
    private var freeDownloads = 1
    /// "Bu site için hatırla" işaretlenmeden verilen yanıt; sekme bu sitedeyken geçerlidir.
    private var downloadAnswer: (host: String, allowed: Bool)?
    /// Sorulması gereken ama yanıtı henüz belli olmayan indirmeler.
    private var undecidedDownloads = 0
    private var waitingDownloads = 0
    private var skippedDownloads = 0

    /// Kullanıcı sayfaya tıkladı ya da bir tuşa bastı.
    func noteInteraction() { freeDownloads = min(3, freeDownloads + 1) }

    /// Sayfayı kullanıcı açtı ya da yeniledi.
    private func restoreDownloads() {
        freeDownloads = max(1, freeDownloads)
        downloadAnswer = nil
    }

    /// Yeni başlayan indirme için bir hak harcar; hak kalmadıysa `confirmDownload` ile sorulmalıdır.
    func claimDownload() -> Bool {
        guard freeDownloads > 0 else { return false }
        freeDownloads -= 1
        return true
    }

    /// Yeni başlayan indirmeyi devralır. İndirmeyi hangi sitenin başlattığı şimdi bellidir; sunucu yanıt verene kadar
    /// sayfa başka bir siteye geçmiş olabilir.
    private func adopt(_ download: WKDownload) {
        if claimDownload() {
            DownloadManager.shared.adopt(download)
        } else {
            undecidedDownloads += 1
            DownloadManager.shared.adopt(download, askingFor: self, host: downloadHost)
        }
        closeIfOnlyDownloading()
    }

    private var downloadHost: String { webView.committedURL?.host() ?? openerHost ?? "" }

    /// Hak kalmadan başlayan indirmeye karar verir. Bekleyenlerin hepsi için tek kart çıkar.
    func confirmDownload(from host: String) async -> Bool {
        defer { forgetDownload() }
        if let saved = SitePermissions.shared.decision(for: host, devices: [.downloads]) { return saved }
        // Kart her zaman ekrandaki siteyi sorar: sayfa değiştiyse eski sitenin indirmesi yeni sitenin adıyla sorulmaz.
        guard host == downloadHost else { return false }
        if let downloadAnswer, downloadAnswer.host == host { return downloadAnswer.allowed }
        if waitingDownloads == 0 { skippedDownloads = 0 }
        // Kart açıkken site sınırsız sayıda bağlantıyı bekletemez.
        guard waitingDownloads < 100 else { skippedDownloads += 1; return false }
        waitingDownloads += 1
        let isAllowed = await askPermission(host: host, devices: [.downloads])
        waitingDownloads -= 1
        if isAllowed, waitingDownloads == 0, skippedDownloads > 0 {
            let count = skippedDownloads
            skippedDownloads = 0
            Task { @MainActor [weak self] in
                // İzin verilen dosyaların kendi bildirimleri bunun üstüne yazmasın.
                try? await Task.sleep(for: .seconds(1.5))
                guard let self else { return }
                DownloadManager.shared.notify("\(count) more file\(count == 1 ? " was" : "s were") skipped. Start the download again to get them.",
                                              icon: "exclamationmark.triangle", in: self.webView, isPrivate: self.isPrivate)
            }
        }
        return isAllowed
    }

    /// İndirmeye karar verildi ya da indirme yanıt gelmeden sonlandı.
    func forgetDownload() {
        undecidedDownloads = max(0, undecidedDownloads - 1)
        closeIfOnlyDownloading()
    }

    /// Bildirimi sekmenin göründüğü pencerede gösterir.
    func notify(_ message: String, icon: String, action: Toast.Action? = nil) {
        if isMini {
            DownloadManager.shared.notify(message, icon: icon, in: webView, isPrivate: true)
        } else {
            store?.showToast(message, icon: icon, action: action)
        }
    }

    /// Kamerayı geçici olarak kapatır/açar (site izni değişmez).
    func toggleCamera() {
        webView.setCameraCaptureState(cameraState == .active ? .muted : .active, completionHandler: nil)
    }

    func toggleMicrophone() {
        webView.setMicrophoneCaptureState(microphoneState == .active ? .muted : .active, completionHandler: nil)
    }

    /// Kamera ve mikrofonu tamamen durdurur.
    func stopCapture() {
        webView.setCameraCaptureState(.none, completionHandler: nil)
        webView.setMicrophoneCaptureState(.none, completionHandler: nil)
    }

    private func updateTitle(_ pageTitle: String?) {
        let next: String
        if let failure {
            next = failure.host
        } else if let pageTitle, !pageTitle.isEmpty {
            next = pageTitle
        } else if isWaking || pendingURL != nil, let placeholderTitle, !placeholderTitle.isEmpty {
            next = placeholderTitle
        } else if let host = shownURL?.host() {
            next = host
        } else {
            next = pendingURL?.host() ?? "New Tab"
        }
        if next != self.pageTitle { self.pageTitle = next }
        showTitle()
    }

    private func showTitle() {
        let next = customTitle ?? pageTitle
        if next != title { title = next }
    }

    private func updateFaviconFromPage() {
        guard let pageURL = webView.committedURL, let host = pageURL.host() else {
            favicon = nil
            faviconHost = nil
            return
        }
        if host == faviconHost, favicon != nil { return }
        if host != faviconHost {
            favicon = nil
            faviconHost = host
        }

        let script = """
        (() => {
          const link = document.querySelector('link[rel~="icon"]') || document.querySelector('link[rel="apple-touch-icon"]');
          return link ? link.href : null;
        })()
        """
        // Sayfanın kendi kodu bu sorguyu değiştiremesin diye ayrı dünyada çalışır.
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self] result in
            let result = try? result.get()
            let iconURL = (result as? String).flatMap { URL(string: $0) }
                ?? URL(string: "/favicon.ico", relativeTo: pageURL)?.absoluteURL
            Task { @MainActor [weak self] in
                guard let self, self.webView.committedURL?.host() == host else { return }
                self.fetchFavicon(from: iconURL, host: host)
            }
        }
    }

    private func fetchFavicon(from iconURL: URL?, host: String?) {
        guard let iconURL else { return }
        faviconHost = host
        let isPrivate = isPrivate
        Task { @MainActor [weak self] in
            // Yalnızca http(s)/data simgeleri; gizli pencerede diske iz bırakmayan oturum.
            guard let image = await FaviconCache.shared.image(for: iconURL, isPrivate: isPrivate) else { return }
            guard let self, self.faviconHost == host else { return }
            self.favicon = image
        }
    }
}

// MARK: - WKNavigationDelegate

extension BrowserTab: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        // Form gönderilmiş bir sayfa uyanırken form yeniden gönderilmez (çift sipariş gibi); sayfa adresinden açılır.
        if isWaking, navigationAction.targetFrame?.isMainFrame == true, let url = navigationAction.request.url,
           let method = navigationAction.request.httpMethod, method != "GET" {
            Task { @MainActor [weak self] in self?.load(url) }
            return (.cancel, preferences)
        }
        let policy = policy(for: navigationAction)
        guard policy == .allow else { return (policy, preferences) }
        // Site ayarları: alt çerçeveler üst sayfanın ayarını izler; target="_blank" (targetFrame == nil) kaynak sekmeyi değiştirmez.
        let isExistingMainFrame = navigationAction.targetFrame?.isMainFrame == true
        let host = isExistingMainFrame ? navigationAction.request.url?.host() : webView.committedURL?.host()
        // Yalnızca GET: yanıt vermeyen bir forma ikinci kez göndermek siparişi iki kez verebilir.
        if isExistingMainFrame, navigationAction.request.httpMethod ?? "GET" == "GET",
           Preferences.shared.upgradesToHTTPS, let host, !URLInput.isLocalHost(host) {
            // Şifreli sürümü olmayan sitede WebKit kendiliğinden http'ye döner.
            preferences.preferredHTTPSNavigationPolicy = .automaticFallbackToHTTP
        }
        if let host {
            preferences.allowsContentJavaScript = SitePermissions.shared.isJavaScriptEnabled(for: host)
            if isExistingMainFrame {
                ContentBlocker.shared.apply(to: webView, host: host)
                SiteStyles.shared.attach(to: webView)
                PasswordAutofill.shared.attach(to: webView)
            }
        }
        return (policy, preferences)
    }

    private static let webSchemes: Set<String> = ["http", "https", "file", "about", "data", "blob", "javascript", "webkit-extension"]

    private func policy(for navigationAction: WKNavigationAction) -> WKNavigationActionPolicy {
        if isPrerender {
            let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
            if navigationAction.shouldPerformDownload || !Self.webSchemes.contains(scheme) { return .cancel }
        }
        if navigationAction.shouldPerformDownload { return .download }

        // zoommtg:, facetime:, tel:, mailto:… web dışı bağlantılar Mac'teki uygulamada açılır; önce sorulur.
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(), !Self.webSchemes.contains(scheme) {
            openExternally(url, from: navigationAction)
            return .cancel
        }

        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url,
           SiteIdentity.canOpen(url, from: webView.committedURL) {
            let flags = navigationAction.modifierFlags
            // Gizli pencerede bağlantılar gizli kalır: yeni gizli pencerede açılır.
            if isPrivate, flags.contains(.command) || flags.contains(.shift) {
                if let store { MiniWindows.shared.openPrivate(url, store: store) }
                return .cancel
            }
            // ⌘ + tık: bağlantıyı arka planda yeni sekmede aç.
            if flags.contains(.command) {
                store?.openTab(url: url, after: self, select: false)
                return .cancel
            }
            // ⇧ + tık: Arc'taki gibi sayfanın üstünde önizleme (Peek).
            if flags.contains(.shift), store?.peekTab !== self {
                store?.openPeek(url: url)
                return .cancel
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        // Sunucu "bunu indir" dediyse dosya gösterilebilir türde olsa da sayfa olarak açılmaz: başkasının yüklediği
        // bir HTML dosyası sitenin kendi sayfası gibi görünemez.
        let disposition = (navigationResponse.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isAttachment = disposition?.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") == true
        if navigationResponse.canShowMIMEType, !isAttachment { return .allow }
        return isPrerender ? .cancel : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        adopt(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        adopt(download)
    }

    /// Yeni sekmede açılıp doğrudan indirmeye dönüşen bağlantı geride boş bir sekme bırakmaz.
    private func closeIfOnlyDownloading() {
        // Oturum bu sırada kaydedildiyse sekmenin adresi indirme bağlantısı görünür; açılışta yeniden indirilmesin.
        store?.scheduleSave()
        guard webView.backForwardList.currentItem == nil, !isPinned, !isFavorite, !isMini, !isPrerender else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            // Sorulacak indirme varsa sekme yanıtı bekler; karar verilince buraya yeniden gelinir.
            guard let self, self.undecidedDownloads == 0, self.displayURL == nil, !self.webView.isLoading,
                  self.webView.backForwardList.currentItem == nil,
                  self.store?.tabs.contains(where: { $0 === self }) == true || self.store?.peekTab === self else { return }
            self.store?.close(self)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        // Sayfa, kullanıcının başlattığından başka bir gezinme başlattı.
        if ownNavigation != nil, navigation !== ownNavigation { track(nil) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        defer { if navigation === ownNavigation { track(nil) } }
        guard let failure = PageFailure(error: error, attempted: webView.url) else { return }
        fail(failure)
    }

    /// Parola isteyen sunucular (modem arayüzü, şirket içi sayfa, deneme sitesi): ad ve parola sorulur.
    /// Parola yalnızca bu sunucuya gider ve Mira kapanana kadar bellekte kalır; hiçbir yere yazılmaz.
    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        let methods = [NSURLAuthenticationMethodDefault, NSURLAuthenticationMethodHTTPBasic,
                       NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM]
        // Sertifika denetimi ve vekil sunucular macOS'a bırakılır. Sayfadaki yabancı bir resim ya da çerçeve
        // parola soramaz: yalnızca adres çubuğunda görünen sitenin kendisi sorabilir.
        guard methods.contains(space.authenticationMethod), !space.isProxy(),
              let host = webView.url?.host(), space.host.caseInsensitiveCompare(host) == .orderedSame else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if isPrerender {
            needsSignIn = true
            completionHandler(.useCredential, nil)
            return
        }
        Task { @MainActor in
            let credential = await askCredential(for: space, isRetry: challenge.previousFailureCount > 0)
            // Vazgeçilirse sunucunun kendi "yetkisiz" sayfası görünür.
            completionHandler(.useCredential, credential)
        }
    }

    private func askCredential(for space: URLProtectionSpace, isRetry: Bool) async -> URLCredential? {
        if webView.window == nil, let store, store.tabs.contains(where: { $0 === self }) {
            store.select(self)
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard let window = webView.window, window.attachedSheet == nil else { return nil }

        let alert = NSAlert()
        alert.messageText = "Sign in to \(space.host)"
        var lines = [isRetry ? "That name or password didn't work. Try again." : "This site asks for a name and password."]
        if !space.receivesCredentialSecurely {
            lines.append("The connection isn't encrypted, so others on the network could read them.")
        }
        alert.informativeText = lines.joined(separator: " ")
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        let name = NSTextField(frame: NSRect(x: 0, y: 32, width: 260, height: 24))
        name.placeholderString = "Name"
        name.contentType = .username
        let secret = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        secret.placeholderString = "Password"
        secret.contentType = .password
        name.nextKeyView = secret
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        fields.addSubview(name)
        fields.addSubview(secret)
        alert.accessoryView = fields
        alert.window.initialFirstResponder = name

        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        guard response == .alertFirstButtonReturn else { return nil }
        return URLCredential(user: name.stringValue, password: secret.stringValue, persistence: .forSession)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if failure != nil { failure = nil }
        track(nil)
        // Yeni sayfaya geçildi: önceki sayfanın medyası ve bekleyen izin isteği artık geçersiz.
        resetMedia()
        cancelPermissionRequest()
        dialogsSuppressed = false
        recentDialogs = []
        freeDownloads = min(1, freeDownloads)
        finder.reset()
        if store?.selectedID == id || store?.miniFindTab === self { store?.pageChangedDuringFind() }
        announcedBlockedPopup = false
        if !blockedPopups.isEmpty { blockedPopups = [] }
        applySiteZoom()
        reader = nil
        isReaderAvailable = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if isMuted { MediaCenter.run("setMuted(true)", in: nil, of: webView) }
        if isWaking {
            isWaking = false
            updateTitle(webView.title)
        }
        updateFaviconFromPage()
        // Önceden yüklenen sayfa açılana kadar geçmişe ve eklentilere bildirilmez (açılınca bildirilir).
        if isPrerender { return }
        if !isPrivate, let url = webView.committedURL { HistoryStore.shared.record(url: url, title: webView.title ?? "") }
        if store?.peekTab !== self, !isMini { ExtensionManager.shared.didChange(self, [.loading, .title, .URL]) }
        PageTranslator.shared.pageDidLoad(self)
        ReaderMode.checkAvailability(of: self)
        if !isPrivate { ReadingList.shared.markRead(url: webView.committedURL) }
        if store?.selectedID == id {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                if self?.store?.selectedID == self?.id { self?.captureThumbnail() }
            }
        }
        store?.scheduleSave()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Hata ekranı açıkken yenilenecek sayfa yok; boş yenileme sekmenin adresini silerdi.
        if isPrerender || failure != nil { return }
        let now = Date()
        if let last = lastProcessCrashAt, now.timeIntervalSince(last) < 10 {
            if let url = webView.url ?? displayURL { fail(PageFailure(url: url, kind: .crashed)) }
            return
        }
        lastProcessCrashAt = now
        webView.reload()
    }
}

// MARK: - WKUIDelegate

extension BrowserTab: WKUIDelegate {
    /// Site kamera/mikrofon istediğinde: kayıtlı karar varsa uygulanır, yoksa sayfanın üstünde izin kartı çıkar.
    func webView(
        _ webView: WKWebView,
        decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo,
        type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        let devices: [MediaDevice] = switch type {
        case .camera: [.camera]
        case .microphone: [.microphone]
        default: [.camera, .microphone]
        }
        guard let host = SiteIdentity.host(of: frame, origin: origin, in: webView) else { return .deny }
        return await askPermission(host: host, devices: devices) ? .grant : .deny
    }

    /// Kayıtlı karar varsa onu uygular, yoksa sayfanın üstünde izin kartı gösterip kullanıcıyı bekler.
    func askPermission(host: String, devices: [MediaDevice]) async -> Bool {
        if isPrerender { return false }
        if let saved = SitePermissions.shared.decision(for: host, devices: devices) { return saved }
        // Aynı anda tek kart görünür: yeni istek öncekini iptal etmez, sırasını bekler.
        return await withCheckedContinuation { continuation in
            if let index = permissionQueue.firstIndex(where: { $0.request.host == host && $0.request.devices == devices }) {
                permissionQueue[index].waiting.append(continuation)
            } else if permissionQueue.count < 5 {
                permissionQueue.append((PermissionRequest(host: host, devices: devices), [continuation]))
                if permissionQueue.count == 1 { permissionRequest = permissionQueue.first?.request }
            } else {
                continuation.resume(returning: false)
            }
        }
    }

    /// Konum (macOS 27'nin açık arayüzü).
    @available(macOS 27.0, *)
    func webView(
        _ webView: WKWebView,
        requestGeolocationPermissionFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo
    ) async -> WKPermissionDecision {
        guard let host = SiteIdentity.host(of: frame, origin: origin, in: webView) else { return .deny }
        return await askPermission(host: host, devices: [.location]) ? .grant : .deny
    }

    /// Konum, eski macOS sürümleri için (WebKit'in Safari'nin de kullandığı iç arayüzü).
    @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
    func legacyGeolocationRequest(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        decisionHandler: @escaping (Bool) -> Void
    ) {
        guard let host = SiteIdentity.host(of: frame, origin: origin, in: webView) else { decisionHandler(false); return }
        Task { @MainActor in decisionHandler(await askPermission(host: host, devices: [.location])) }
    }

    /// Ekran paylaşımı (Meet, Zoom, Discord…): izin verilirse macOS'un ekran/pencere seçicisi açılır.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func displayCaptureRequest(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        withSystemAudio: Bool,
        decisionHandler: @escaping (Int) -> Void
    ) {
        guard let host = SiteIdentity.host(of: frame, origin: origin, in: webView) else { decisionHandler(0); return }
        Task { @MainActor in
            // 0: reddet, 1: ekran seçici (WKDisplayCapturePermissionDecision)
            decisionHandler(await askPermission(host: host, devices: [.screen]) ? 1 : 0)
        }
    }

    /// target="_blank" ve window.open istekleri yeni sekmede açılır.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if isPrerender { return nil }
        // Boş adres sayfanın kendi dolduracağı penceredir. data: ve web'den gelen file: adreslerini WebKit zaten
        // yüklemez; geride boş bir sekme kalmasın.
        let target = navigationAction.request.url
        let isBlank = target.map { $0.absoluteString.isEmpty || $0.scheme?.lowercased() == "about" } ?? true
        let scheme = target?.scheme?.lowercased()
        if scheme == "data" || (scheme == "file" && webView.committedURL?.isFileURL != true) { return nil }
        guard allowsPopup(navigationAction) else {
            blockPopup(isBlank ? nil : target)
            return nil
        }
        // Gizli sayfanın açtığı pencereler normal sekmeye düşmesin: aynı gizli pencerede açılır;
        // about:blank (OAuth/yazdırma ara penceresi) mevcut sayfayı silmez.
        if isPrivate {
            if !isBlank { webView.load(navigationAction.request) }
            return nil
        }
        guard let tab = store?.openTab(url: nil, configuration: configuration, after: self) else { return nil }
        // Pencere, açan sayfanın bir indirme hakkını kullanır; yoksa her yeni pencere sorulmadan bir dosya indirebilirdi.
        tab.openerID = id
        tab.openerHost = downloadHost
        tab.freeDownloads = claimDownload() ? 1 : 0
        tab.downloadAnswer = downloadAnswer
        return tab.webView
    }

    /// Pencere yalnızca gerçek bir tıklama ya da tuşla açılır; betik bir tıklamayla birden çok pencere açamaz.
    private func allowsPopup(_ action: WKNavigationAction) -> Bool {
        if let host = webView.committedURL?.host(), SitePermissions.shared.allowsPopups(for: host) { return true }
        guard SiteIdentity.isUserInitiated(action) else { return false }
        guard action.navigationType == .other else { return true }
        defer { lastPopupAt = Date() }
        return Date().timeIntervalSince(lastPopupAt) > 0.8
    }

    private func blockPopup(_ url: URL?) {
        blockedPopups.append(url)
        if blockedPopups.count > 50 { blockedPopups.removeFirst() }
        // Bildirim sayfa başına bir kez çıkar; sonrakiler site panelinde sayılır.
        guard !announcedBlockedPopup, store?.selectedID == id, let host = webView.committedURL?.host() else { return }
        announcedBlockedPopup = true
        store?.showBlockedPopup(of: self, host: host)
    }

    /// Kullanıcı bu sitenin pencerelerine izin verdi: engellenen son pencere açılır, sonrakiler sorulmaz.
    func allowPopups() {
        guard let host = webView.committedURL?.host() else { return }
        if !isPrivate { SitePermissions.shared.setPopups(true, for: host) }
        let url = blockedPopups.compactMap { $0 }.last
        blockedPopups = []
        if let url { store?.openTab(url: url, after: self) }
    }

    func webViewDidClose(_ webView: WKWebView) {
        if isMini { webView.window?.performClose(nil); return }
        store?.close(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await presentDialog(message: message, frame: frame, buttons: ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await presentDialog(message: message, frame: frame, buttons: ["OK", "Cancel"])?.button == 0
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        guard let result = await presentDialog(message: prompt, frame: frame, buttons: ["OK", "Cancel"], input: defaultText ?? ""),
              result.button == 0 else { return nil }
        return result.text
    }

    /// Web dışı bir bağlantıyı Mac'teki uygulamasında açar. Reklam çerçevesi tıklama olmadan uygulama açamaz;
    /// her açılış kullanıcıya sorulur (mailto tıklaması hariç).
    private func openExternally(_ url: URL, from action: WKNavigationAction) {
        let isClick = SiteIdentity.isUserInitiated(action) && action.navigationType == .linkActivated
        guard isClick || action.sourceFrame.isMainFrame else { return }
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: url) else {
            if isClick { store?.showToast("No app can open this link", icon: "exclamationmark.triangle") }
            return
        }
        if url.scheme?.lowercased() == "mailto", isClick {
            // Bir tıklama tek bir mesaj penceresi açar.
            guard Date().timeIntervalSince(lastExternalPrompt) > 1 else { return }
            lastExternalPrompt = Date()
            NSWorkspace.shared.open(url)
            return
        }
        // Art arda açma denemeleri tek soruya iner.
        guard Date().timeIntervalSince(lastExternalPrompt) > 3, let window = webView.window, window.attachedSheet == nil else { return }
        lastExternalPrompt = Date()
        let appName = FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
        // Soruyu gerçekten soran çerçevenin adı yazar; gömülü bir reklam sitenin adını kullanamaz.
        let host = SiteIdentity.host(of: action.sourceFrame, origin: action.sourceFrame.securityOrigin, in: webView)
        let alert = NSAlert()
        alert.messageText = "\(host.map { $0.isEmpty ? "This page" : $0 } ?? "An embedded page") wants to open “\(appName)”"
        alert.informativeText = "Link: \(url.absoluteString.prefix(120))"
        alert.icon = NSWorkspace.shared.icon(forFile: appURL.path)
        let open = alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        // Sayfada yazarken ya da çift tıklarken çıkan soru yanlışlıkla onaylanmasın.
        open.keyEquivalent = ""
        open.isEnabled = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            open.isEnabled = true
        }
        alert.beginSheetModal(for: window) { [weak self] response in
            self?.lastExternalPrompt = Date()
            if response == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
        }
    }

    /// Sayfa iletişim kutusu. Eskiden uygulama genelinde modaldı: bir site art arda alert açarak
    /// tüm tarayıcıyı kilitleyebiliyordu. Artık yalnızca kendi penceresine bağlı bir sayfa (sheet);
    /// başlıkta kutuyu açan çerçevenin gerçek kökeni yazar ve sık açılırsa susturulabilir.
    private func presentDialog(message: String, frame: WKFrameInfo, buttons: [String], input: String? = nil) async -> (button: Int, text: String)? {
        if isPrerender { return nil }
        guard !dialogsSuppressed else { return nil }
        // Arka plandaki sekme iletişim kutusu açarsa önce o sekmeye geçilir (Chrome gibi).
        if webView.window == nil, let store, store.tabs.contains(where: { $0 === self }) {
            store.select(self)
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard let window = webView.window, window.attachedSheet == nil else { return nil }

        let now = Date()
        recentDialogs = recentDialogs.filter { now.timeIntervalSince($0) < 15 } + [now]

        let alert = NSAlert()
        let origin = frame.securityOrigin
        // Kimliği belirsiz bir çerçeve sitenin kendisi gibi konuşamaz.
        if let host = SiteIdentity.host(of: frame, origin: origin, in: webView) {
            alert.messageText = "\(host.isEmpty ? "This page" : host) says:"
        } else {
            alert.messageText = "An embedded page on \(webView.committedURL?.host() ?? "this site") says:"
        }
        alert.informativeText = message.count > 2000 ? String(message.prefix(2000)) + "…" : message
        buttons.forEach { alert.addButton(withTitle: $0) }
        if buttons.count > 1 { alert.buttons.last?.keyEquivalent = "\u{1b}" }
        var field: NSTextField?
        if let input {
            let textField = NSTextField(string: input)
            textField.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
            alert.accessoryView = textField
            alert.window.initialFirstResponder = textField
            field = textField
        }
        if recentDialogs.count > 2 {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Prevent this page from creating more dialogs"
        }
        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        if alert.suppressionButton?.state == .on { dialogsSuppressed = true }
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return (index, field?.stringValue ?? "")
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        return panel.runModal() == .OK ? panel.urls : nil
    }
}

// MARK: - Web eklentileri

extension BrowserTab: WKWebExtensionTab {
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        ExtensionManager.shared.window
    }

    func indexInWindow(for context: WKWebExtensionContext) -> Int {
        store?.orderedTabs.firstIndex { $0 === self } ?? NSNotFound
    }

    func webView(for context: WKWebExtensionContext) -> WKWebView? { webView }
    func title(for context: WKWebExtensionContext) -> String? { pageTitle }
    func isPinned(for context: WKWebExtensionContext) -> Bool { isPinned || isFavorite }
    func url(for context: WKWebExtensionContext) -> URL? { displayURL }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !isLoading }
    func isSelected(for context: WKWebExtensionContext) -> Bool { store?.selectedID == id }
    func isPlayingAudio(for context: WKWebExtensionContext) -> Bool { media?.isAudible ?? false }
    func isMuted(for context: WKWebExtensionContext) -> Bool { isMuted }

    func setMuted(_ muted: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        setMuted(muted)
        completionHandler(nil)
    }

    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        store?.select(self)
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        store?.close(self)
        completionHandler(nil)
    }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        guard SiteIdentity.canExtensionOpen(url) else { completionHandler(URLError(.unsupportedURL)); return }
        load(url)
        completionHandler(nil)
    }

    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        track(fromOrigin ? webView.reloadFromOrigin() : webView.reload())
        completionHandler(nil)
    }

    func goBack(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        track(webView.goBack())
        completionHandler(nil)
    }

    func goForward(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        track(webView.goForward())
        completionHandler(nil)
    }
}

// MARK: - Bildirim rozeti

extension BrowserTab {
    private static let leadingCount = try! NSRegularExpression(pattern: #"^\s*[\(\[](\d{1,4}\+?)[\)\]]\s*"#)
    private static let inlineCount = try! NSRegularExpression(pattern: #"\((\d{1,3}\+?)\)\s*[-–—|]"#)

    /// Sitenin başlığa yazdığı okunmamış sayısı: "(3) WhatsApp", "[12] Discord", "Gelen Kutusu (5) - Gmail".
    /// Arc'taki gibi kenar çubuğunda rozet olarak gösterilir.
    var notificationBadge: String? {
        let range = NSRange(pageTitle.startIndex..., in: pageTitle)
        // Başlığın ortasındaki sayı yalnızca e-posta sayfalarında okunur ("Film (2024) - IMDb" rozet olmasın).
        let lower = pageTitle.lowercased()
        let isMail = lower.contains("mail") || lower.contains("inbox") || lower.contains("gelen kutusu") || lower.contains("outlook")
        for regex in isMail ? [Self.leadingCount, Self.inlineCount] : [Self.leadingCount] {
            if let match = regex.firstMatch(in: pageTitle, range: range), let r = Range(match.range(at: 1), in: pageTitle) {
                let value = String(pageTitle[r])
                guard value != "0" else { return nil }
                return (Int(value.filter(\.isNumber)) ?? 0) > 99 ? "99+" : value
            }
        }
        return nil
    }

    /// Başlıktaki "(3) " öneki olmadan: sayı zaten rozette görünür. Kullanıcının verdiği ad olduğu gibi kalır.
    var cleanTitle: String {
        if let customTitle { return customTitle }
        let range = NSRange(title.startIndex..., in: title)
        return Self.leadingCount.stringByReplacingMatches(in: title, range: range, withTemplate: "")
    }
}
