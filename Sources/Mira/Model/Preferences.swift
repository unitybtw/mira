import AppKit
import Foundation

/// Arama motorları; adres çubuğuna yazılan sorgular buna gider.
enum SearchEngine: String, CaseIterable, Identifiable {
    case google, duckDuckGo, bing, ecosia, brave, startpage

    var id: String { rawValue }

    var name: String {
        switch self {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        case .bing: "Bing"
        case .ecosia: "Ecosia"
        case .brave: "Brave Search"
        case .startpage: "Startpage"
        }
    }

    private var base: String {
        switch self {
        case .google: "https://www.google.com/search"
        case .duckDuckGo: "https://duckduckgo.com/"
        case .bing: "https://www.bing.com/search"
        case .ecosia: "https://www.ecosia.org/search"
        case .brave: "https://search.brave.com/search"
        case .startpage: "https://www.startpage.com/do/search"
        }
    }

    func url(for query: String) -> URL {
        var components = URLComponents(string: base)!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url!
    }
}

/// Dışarıdan (başka uygulamalardan) gelen bağlantıların nasıl açılacağı.
enum ExternalLinkMode: String, CaseIterable, Identifiable {
    case miniWindow, newTab, peek

    var id: String { rawValue }
    var name: String {
        switch self {
        case .miniWindow: "In a mini window"
        case .newTab: "In a new tab"
        case .peek: "In a preview"
        }
    }
}

/// Kenar çubuğunun görünümü: Arc'taki gibi pencereyle bütün ya da macOS 26'nın ayrı cam paneli.
enum SidebarStyle: String, CaseIterable, Identifiable {
    case arc, glass

    var id: String { rawValue }
    var name: String {
        switch self {
        case .arc: "Blended"
        case .glass: "Glass"
        }
    }
}

/// Açık / koyu görünüm; "System" macOS'un ayarını izler.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var icon: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}

/// Kullanıcı ayarları; UserDefaults'ta tutulur.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let defaults = UserDefaults.standard

    @Published var searchEngine: SearchEngine {
        didSet { defaults.set(searchEngine.rawValue, forKey: "mira.searchEngine") }
    }

    /// Bugünün sekmeleri kaç saat kullanılmazsa arşive gider; 0 = hiçbir zaman.
    @Published var archiveAfterHours: Int {
        didSet { defaults.set(archiveAfterHours, forKey: "mira.archiveAfterHours") }
    }

    /// Kaç günden eski ziyaretler geçmişten silinir; 0 = hiçbir zaman.
    @Published var keepsHistoryDays: Int {
        didSet { defaults.set(keepsHistoryDays, forKey: "mira.keepsHistoryDays") }
    }

    /// Kaç dakika bakılmayan sekme uyutulur; 0 = hiçbir zaman.
    @Published var sleepAfterMinutes: Int {
        didSet { defaults.set(sleepAfterMinutes, forKey: "mira.sleepAfterMinutes") }
    }

    /// Komut çubuğundaki en üst site önerisi Enter'a basılmadan arka planda yüklenmeye başlar.
    @Published var preloadsTopResult: Bool {
        didSet { defaults.set(preloadsTopResult, forKey: "mira.preloadsTopResult") }
    }

    /// Kenar çubuğu pencereyle bütün mü, ayrı cam panel mi.
    @Published var sidebarStyle: SidebarStyle {
        didSet { defaults.set(sidebarStyle.rawValue, forKey: "mira.sidebarStyle") }
    }

    /// http adresleri önce şifreli olarak açılmayı denesin mi.
    @Published var upgradesToHTTPS: Bool {
        didSet { defaults.set(upgradesToHTTPS, forKey: "mira.upgradesToHTTPS") }
    }

    /// Kopyalanan ve paylaşılan bağlantılardan takip parçaları (utm_…, fbclid) çıkarılsın mı.
    @Published var cleansCopiedLinks: Bool {
        didSet { defaults.set(cleansCopiedLinks, forKey: "mira.cleansCopiedLinks") }
    }

    /// İlk açılıştaki karşılama ve kurulum akışı tamamlandı mı.
    @Published var hasOnboarded: Bool {
        didSet { defaults.set(hasOnboarded, forKey: "mira.hasOnboarded") }
    }

    /// Sesli video oynayan sekmeden çıkınca videoyu PiP penceresine al.
    @Published var autoPictureInPicture: Bool {
        didSet { defaults.set(autoPictureInPicture, forKey: "mira.autoPiP") }
    }

    /// Uygulamanın, kenar çubuğu renklerinin ve web sayfalarının açık/koyu görünümü.
    @Published var appearance: AppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: "mira.appearance")
            applyAppearance()
        }
    }

    /// NSApp'e uygulanır; pencereler, Ayarlar, Dock simgesi ve web sayfaları (prefers-color-scheme) birlikte değişir.
    func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        syncAppIcon()
    }

    private var lastAppliedDarkIcon: Bool?
    private var cachedDarkIcon: NSImage?
    private var cachedLightIcon: NSImage?

    /// Dock simgesini etkin açık/koyu görünüme göre günceller (sistem modu veya uygulama ayarı).
    func syncAppIcon() {
        let isDark: Bool
        switch appearance {
        case .dark:
            isDark = true
        case .light:
            isDark = false
        case .system:
            if let match = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) {
                isDark = match == .darkAqua
            } else {
                isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
            }
        }
        guard lastAppliedDarkIcon != isDark else { return }
        let image: NSImage?
        if isDark {
            if cachedDarkIcon == nil, let url = Bundle.main.url(forResource: "AppIcon-Dark", withExtension: "png") {
                cachedDarkIcon = NSImage(contentsOf: url)
            }
            image = cachedDarkIcon
        } else {
            if cachedLightIcon == nil, let url = Bundle.main.url(forResource: "AppIcon-Light", withExtension: "png") {
                cachedLightIcon = NSImage(contentsOf: url)
            }
            image = cachedLightIcon
        }
        if let image {
            lastAppliedDarkIcon = isDark
            NSApp?.applicationIconImage = image
        }
    }

    private var themeObserver: NSObjectProtocol?

    @Published var externalLinkMode: ExternalLinkMode {
        didSet { defaults.set(externalLinkMode.rawValue, forKey: "mira.externalLinkMode") }
    }

    private init() {
        searchEngine = SearchEngine(rawValue: defaults.string(forKey: "mira.searchEngine") ?? "") ?? .google
        hasOnboarded = defaults.bool(forKey: "mira.hasOnboarded")
        archiveAfterHours = defaults.object(forKey: "mira.archiveAfterHours") as? Int ?? 12
        keepsHistoryDays = max(0, defaults.integer(forKey: "mira.keepsHistoryDays"))
        sleepAfterMinutes = defaults.object(forKey: "mira.sleepAfterMinutes") as? Int ?? 30
        preloadsTopResult = defaults.object(forKey: "mira.preloadsTopResult") as? Bool ?? true
        upgradesToHTTPS = defaults.object(forKey: "mira.upgradesToHTTPS") as? Bool ?? true
        cleansCopiedLinks = defaults.object(forKey: "mira.cleansCopiedLinks") as? Bool ?? true
        autoPictureInPicture = defaults.object(forKey: "mira.autoPiP") as? Bool ?? true
        sidebarStyle = SidebarStyle(rawValue: defaults.string(forKey: "mira.sidebarStyle") ?? "") ?? .arc
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "mira.appearance") ?? "") ?? .system
        externalLinkMode = ExternalLinkMode(rawValue: defaults.string(forKey: "mira.externalLinkMode") ?? "") ?? .miniWindow
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Sistem görünümü güncellendikten kısa bir an sonra yeni simgeyi uygula.
                DispatchQueue.main.async { self?.syncAppIcon() }
            }
        }
    }

    // MARK: - Varsayılan tarayıcı

    var isDefaultBrowser: Bool {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return false }
        return handler.resolvingSymlinksInPath().standardizedFileURL == Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL
    }

    /// macOS kullanıcıdan onay ister; onaydan sonra http ve https bağlantıları Mira'da açılır.
    func makeDefaultBrowser() async {
        let app = Bundle.main.bundleURL
        for scheme in ["http", "https"] {
            try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme)
        }
        objectWillChange.send()
    }
}

/// Site başına yakınlaştırma (Safari ve Chrome gibi); 100% olan siteler kaydedilmez.
@MainActor
enum SiteZoom {
    static let steps: [CGFloat] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    private static let key = "mira.siteZoom"

    static func value(for host: String?) -> CGFloat {
        guard let host = normalized(host),
              let stored = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[host] else { return 1 }
        return CGFloat(stored)
    }

    static func set(_ zoom: CGFloat, for host: String?) {
        guard let host = normalized(host) else { return }
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]
        if abs(zoom - 1) < 0.001 { all.removeValue(forKey: host) } else { all[host] = Double(zoom) }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func removeAll() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Yakınlaştırması kayıtlı siteler.
    static var hosts: [String] {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:]).keys.sorted()
    }

    private static func normalized(_ host: String?) -> String? {
        guard let host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
