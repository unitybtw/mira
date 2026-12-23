import Foundation
import WebKit

/// Bir adresin kime ait olduğu ve bir sayfanın nereye gidebileceği: şifre eşleştirme, açılır pencere,
/// izin ve eklenti denetimleri aynı kuralları buradan kullanır.
enum SiteIdentity {
    // MARK: Site

    /// macOS'un kendi ortak son ek listesi (Public Suffix List): "or.jp", "myshopify.com", "s3.amazonaws.com"…
    /// altındaki her ad ayrı bir sahibindir. Liste macOS ile güncellenir; bulunamazsa küçük yedek liste kullanılır.
    private typealias SuffixCheck = @convention(c) (CFString) -> Bool
    private static let systemCheck: SuffixCheck? = {
        guard let handle = dlopen("/System/Library/Frameworks/CFNetwork.framework/CFNetwork", RTLD_LAZY),
              let symbol = dlsym(handle, "_CFHostIsDomainTopLevel") else { return nil }
        return unsafeBitCast(symbol, to: SuffixCheck.self)
    }()

    /// Sistem listesinde olmayan ama alt adları ayrı kişilere ait barındırma hizmetleri ve yedek kayıtlar.
    private static let sharedHosts: Set<String> = [
        "github.io", "gitlab.io", "vercel.app", "netlify.app", "pages.dev", "herokuapp.com", "appspot.com",
        "web.app", "firebaseapp.com", "onrender.com", "fly.dev", "railway.app", "workers.dev", "azurewebsites.net",
        "cloudfront.net", "amazonaws.com", "blogspot.com", "wordpress.com", "tumblr.com", "notion.site",
        "wixsite.com", "weebly.com", "myshopify.com", "ngrok.io", "ngrok-free.app", "duckdns.org",
    ]
    private static let secondLevel: Set<String> = [
        "com", "co", "org", "net", "gov", "edu", "ac", "gen", "bel", "web", "av", "k12", "ltd", "plc", "or", "ne", "go", "gob",
    ]

    private static func isShared(_ suffix: String) -> Bool {
        if sharedHosts.contains(suffix) { return true }
        if let systemCheck { return systemCheck(suffix as CFString) }
        let labels = suffix.split(separator: ".")
        return labels.count == 1 || (labels.count == 2 && labels[1].count == 2 && secondLevel.contains(String(labels[0])))
    }

    /// Alan adının sahibini belirleyen kısmı: "accounts.google.com" → "google.com", "a.or.jp" → "a.or.jp".
    /// IP adresleri bölünmez.
    static func site(of host: String) -> String {
        let host = normalize(host)
        if host.contains(":") { return host }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count > 1, !(labels.count == 4 && labels.allSatisfy { UInt8($0) != nil }) else { return labels.joined(separator: ".") }
        // En uzun ortak son ekten bir fazlası sitenin kendisidir.
        for start in 1..<labels.count where isShared(labels[start...].joined(separator: ".")) {
            return labels[(start - 1)...].joined(separator: ".")
        }
        return labels.suffix(2).joined(separator: ".")
    }

    static func normalize(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Arayüzde gösterilen ad. Yalnızca baştaki "www." atılır: her yerdeki "www." atılsaydı
    /// "pwww.aypal.com" ekranda "paypal.com" görünürdü.
    static func display(_ url: URL?) -> String? {
        url?.host().map { $0.lowercased().hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }

    // MARK: Çerçeveler

    /// Çerçevenin sunucusu. Kimliği belirsiz gömülü çerçevede (sandbox, data:) nil döner: böyle bir çerçeve
    /// kendisini gösteren sitenin adını ya da izinlerini kullanamaz.
    @MainActor
    static func host(of frame: WKFrameInfo, origin: WKSecurityOrigin, in webView: WKWebView) -> String? {
        if !origin.host.isEmpty { return origin.host }
        return frame.isMainFrame ? webView.committedURL?.host() ?? "" : nil
    }

    // MARK: Adresler

    /// Sayfanın yeni sekmede ya da önizlemede açtırabileceği adresler. data: adresleri adres çubuğunda
    /// gerçek bir site göstermeden sahte sayfa açmaya yarar; file: yalnızca yerel bir sayfadan açılır.
    static func canOpen(_ url: URL, from page: URL?) -> Bool {
        switch url.scheme?.lowercased() {
        case "http", "https": true
        case "file": page?.isFileURL == true
        case "webkit-extension": page?.scheme?.lowercased() == "webkit-extension"
        default: false
        }
    }

    /// Eklentinin açabileceği adresler: web ve kendi sayfaları; yerel dosyalar değil.
    static func canExtensionOpen(_ url: URL) -> Bool {
        ["http", "https", "about", "webkit-extension"].contains(url.scheme?.lowercased() ?? "")
    }

    /// İstek gerçek bir tıklama ya da tuşla mı başladı? WebKit bilgiyi vermezse eski davranış korunur.
    @MainActor
    static func isUserInitiated(_ action: WKNavigationAction) -> Bool {
        guard action.responds(to: NSSelectorFromString("_isUserInitiated")) else { return true }
        return action.value(forKey: "_isUserInitiated") as? Bool ?? true
    }
}

extension WKWebView {
    private static let knowsCommittedURL = instancesRespond(to: NSSelectorFromString("_committedURL"))

    /// Ekranda gerçekten duran sayfanın adresi; ilk sayfa gelene kadar nil. `url` ise sayfa başka bir yere gitmek
    /// istediği anda, orası daha yanıt vermeden değişir: izin ve kimlik kararları ona dayanırsa bir sayfa
    /// yanıt vermeyen bir bankanın adıyla soru sorabilirdi.
    var committedURL: URL? {
        Self.knowsCommittedURL ? value(forKey: "_committedURL") as? URL : url
    }
}
