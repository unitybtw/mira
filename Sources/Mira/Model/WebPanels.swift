import AppKit
import SwiftUI
import WebKit

/// Zen, Opera ve Edge'deki web panelleri: sağ kenarda telefon görünümünde açık duran siteler
/// (WhatsApp, Spotify, çeviri…). İlk sekme her zaman alanın notlarıdır (Arc Notes gibi).
struct WebPanel: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    /// Telefon görünümü (dar panelde sitelerin mobil sürümü daha iyi görünür).
    var isMobile = true

    var host: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

@MainActor
final class WebPanels: NSObject, ObservableObject {
    static let shared = WebPanels()
    /// Notlar sekmesinin sabit kimliği.
    static let notesID = UUID(uuidString: "00000000-0000-0000-0000-00000000A0E5")!

    @Published private(set) var panels: [WebPanel] = []
    /// Görünen panel; nil ise sağ panel kapalı.
    @Published private(set) var activeID: UUID?
    @Published var isAdding = false
    /// Paneldeki sayfa başka bir siteye geçtiyse başlıkta o sitenin adı görünür.
    @Published private(set) var currentHosts: [UUID: String] = [:]
    /// Alanlara göre notlar.
    @Published private(set) var notes: [String: String]

    weak var store: BrowserStore?
    private var webViews: [UUID: WKWebView] = [:]
    private var lastActiveID: UUID?
    private let defaults = UserDefaults.standard
    private var saveNotesTask: Task<Void, Never>?

    static let mobileAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

    /// Panel eklerken önerilen siteler (yalnızca simge ve ad; ağdan bir şey istenmez).
    struct Suggestion { let name: String; let url: String; let icon: String; let color: NSColor; let isMobile: Bool }
    static let suggestions: [Suggestion] = [
        Suggestion(name: "WhatsApp", url: "https://web.whatsapp.com", icon: "message.fill", color: .systemGreen, isMobile: false),
        Suggestion(name: "Telegram", url: "https://web.telegram.org/a/", icon: "paperplane.fill", color: .systemBlue, isMobile: false),
        Suggestion(name: "Spotify", url: "https://open.spotify.com", icon: "music.note", color: .systemGreen, isMobile: false),
        Suggestion(name: "YouTube Music", url: "https://music.youtube.com", icon: "play.circle.fill", color: .systemRed, isMobile: true),
        Suggestion(name: "Translation", url: "https://translate.google.com", icon: "character.bubble.fill", color: .systemBlue, isMobile: true),
        Suggestion(name: "Calendar", url: "https://calendar.google.com", icon: "calendar", color: .systemOrange, isMobile: true),
        Suggestion(name: "Gmail", url: "https://mail.google.com", icon: "envelope.fill", color: .systemRed, isMobile: true),
        Suggestion(name: "X", url: "https://x.com", icon: "bubble.left.fill", color: .labelColor, isMobile: true),
    ]

    private override init() {
        notes = defaults.dictionary(forKey: "mira.notes") as? [String: String] ?? [:]
        super.init()
        if let data = defaults.data(forKey: "mira.webPanels"), let saved = try? JSONDecoder().decode([WebPanel].self, from: data) {
            panels = saved
        }
    }

    var isVisible: Bool { activeID != nil }
    var activePanel: WebPanel? { panels.first { $0.id == activeID } }

    // MARK: Gösterme

    func toggle() {
        isVisible ? hide() : show(lastActiveID ?? Self.notesID)
    }

    func show(_ id: UUID) {
        // Sağda tek panel olur: Mira AI açıksa kapanır.
        if AIPresence.shared.isVisible { AIAssistant.shared.toggle() }
        if store?.isPaletteVisible == true { store?.hidePalette() }
        let target = (id == Self.notesID || panels.contains { $0.id == id }) ? id : Self.notesID
        withAnimation(BrowserStore.spring) {
            activeID = target
            isAdding = false
        }
        lastActiveID = target
    }

    func hide() {
        withAnimation(BrowserStore.spring) { activeID = nil }
    }

    // MARK: Paneller

    func add(url: URL, title: String? = nil, isMobile: Bool = true) {
        let panel = WebPanel(url: url, title: title ?? (url.host() ?? url.absoluteString), isMobile: isMobile)
        withAnimation(BrowserStore.snappy) { panels.append(panel) }
        save()
        show(panel.id)
    }

    /// Açık sekmedeki sayfayı panele taşır.
    func addCurrentPage() {
        guard let tab = store?.selectedTab, let url = tab.displayURL else { return }
        add(url: url, title: tab.title)
    }

    func remove(_ panel: WebPanel) {
        webViews[panel.id] = nil
        currentHosts[panel.id] = nil
        withAnimation(BrowserStore.snappy) { panels.removeAll { $0.id == panel.id } }
        if activeID == panel.id { show(Self.notesID) }
        save()
    }

    func setMobile(_ isMobile: Bool, for panel: WebPanel) {
        guard let index = panels.firstIndex(where: { $0.id == panel.id }) else { return }
        panels[index].isMobile = isMobile
        save()
        if let webView = webViews[panel.id] {
            webView.customUserAgent = isMobile ? Self.mobileAgent : nil
            webView.reload()
        }
    }

    func reload(_ panel: WebPanel) { webViews[panel.id]?.reload() }

    func goBack(_ panel: WebPanel) { webViews[panel.id]?.goBack() }

    func openInTab(_ panel: WebPanel) {
        let url = webViews[panel.id]?.committedURL ?? panel.url
        _ = store?.openTab(url: url)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(panels) { defaults.set(data, forKey: "mira.webPanels") }
    }

    /// Paneller açık kaldıkça sayfaları canlı kalır (müzik çalmaya, mesajlar gelmeye devam eder).
    func webView(for panel: WebPanel) -> WKWebView {
        if let webView = webViews[panel.id] { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = panel.isMobile ? Self.mobileAgent : nil
        webView.allowsBackForwardNavigationGestures = true
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.load(URLRequest(url: panel.url))
        webViews[panel.id] = webView
        return webView
    }

    // MARK: Notlar

    func note(for spaceID: UUID) -> String { notes[spaceID.uuidString] ?? "" }

    func setNote(_ text: String, for spaceID: UUID) {
        notes[spaceID.uuidString] = text.isEmpty ? nil : text
        // Yazarken her harfte değil, kısa bir duraksamadan sonra kaydedilir.
        saveNotesTask?.cancel()
        saveNotesTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.defaults.set(self.notes, forKey: "mira.notes")
        }
    }
}

extension WebPanels: WKUIDelegate, WKNavigationDelegate {
    /// Panelde yeni pencere açmak isteyen bağlantılar tarayıcıda yeni sekmede açılır.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, SiteIdentity.canOpen(url, from: webView.committedURL),
           SiteIdentity.isUserInitiated(navigationAction) { _ = store?.openTab(url: url) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // ⌘ + tık: tarayıcıda yeni sekme.
        if navigationAction.navigationType == .linkActivated, navigationAction.modifierFlags.contains(.command),
           let url = navigationAction.request.url, SiteIdentity.canOpen(url, from: webView.committedURL) {
            _ = store?.openTab(url: url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let id = webViews.first(where: { $0.value === webView })?.key else { return }
        let host = SiteIdentity.display(webView.committedURL)
        if currentHosts[id] != host { currentHosts[id] = host }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
