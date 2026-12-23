import Foundation
import WebKit

/// Engelleyicinin ayrı ayrı açılıp kapanabilen bölümleri.
enum BlockerCategory: String, CaseIterable, Identifiable {
    case ads, trackers, cookies, youtube

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ads: "Ads"
        case .trackers: "Trackers"
        case .cookies: "Cookie banners"
        case .youtube: "YouTube ads"
        }
    }

    var detail: String {
        switch self {
        case .ads: "Blocks ad servers and ad slots on pages."
        case .trackers: "Blocks analytics and tracking scripts that follow you across sites."
        case .cookies: "Hides \"Accept cookies\" pop-ups. Scrolling may be affected on some sites."
        case .youtube: "Quietly skips ads before and during videos."
        }
    }

    /// Çerez pencerelerini gizlemek bazı sitelerde sorun çıkarabileceği için başta kapalı.
    var defaultValue: Bool { self != .cookies }
}

/// Reklam ve izleyici engelleyici: WebKit içerik kuralları (ağ isteklerini ve sayfadaki reklam
/// alanlarını engeller) ve YouTube için ayrı bir dünyada çalışan küçük bir reklam atlayıcı.
/// Sayfanın kendi betikleri bu dünyayı göremez.
@MainActor
final class ContentBlocker {
    static let shared = ContentBlocker()

    private static let enabledKey = "mira.blocker.enabled"
    private static let world = WKContentWorld.world(name: "MiraBlocker")
    private var lists: [BlockerCategory: WKContentRuleList] = [:]
    private let configured = NSHashTable<WKUserContentController>.weakObjects()

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    func isOn(_ category: BlockerCategory) -> Bool {
        UserDefaults.standard.object(forKey: "mira.blocker." + category.rawValue) as? Bool ?? category.defaultValue
    }

    func set(_ category: BlockerCategory, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: "mira.blocker." + category.rawValue)
    }

    // MARK: - Kuralları derleme

    /// Kuralları derler (ilk seferde biraz sürer, sonra WebKit önbellekten yükler).
    func prepare() async {
        guard lists.isEmpty, let store = WKContentRuleListStore.default() else { return }
        // Eski sürümün tek listesi artık kullanılmıyor.
        try? await store.removeContentRuleList(forIdentifier: "mira-blocker-v1")
        for (category, json) in BlockerRules.lists {
            do {
                lists[category] = try await store.compileContentRuleList(
                    forIdentifier: "mira-\(category.rawValue)-\(BlockerRules.version)", encodedContentRuleList: json
                )
            } catch {
                NSLog("Mira blocker (\(category.rawValue)) failed to compile: \(error.localizedDescription)")
            }
        }
    }

    /// Kuralları uygular; reklam engelleyicinin kapatıldığı sitelerde kaldırır.
    func apply(to webView: WKWebView, host: String? = nil) {
        let controller = webView.configuration.userContentController
        installScript(on: controller)
        let siteAllows = (host ?? webView.committedURL?.host()).map { SitePermissions.shared.isBlockerEnabled(for: $0) } ?? true
        for (category, list) in lists {
            controller.remove(list)
            if isEnabled && siteAllows && isOn(category) { controller.add(list) }
        }
    }

    // MARK: - YouTube ve çerez betiği

    private static let marker = "/* mira-blocker */"

    private func installScript(on controller: WKUserContentController) {
        guard !configured.contains(controller) else { return }
        configured.add(controller)
        addScript(to: controller)
    }

    private func addScript(to controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(
            source: Self.marker + "\nwindow.__miraBlockerConfig = \(configJSON);\n" + BlockerRules.script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world
        ))
    }

    /// Ayar değişince hem açık sayfalar hem de sonraki yüklemeler için WKUserScript güncellenir.
    func updateScripts(in webViews: [WKWebView]) {
        for controller in configured.allObjects {
            let others = controller.userScripts.filter { !$0.source.hasPrefix(Self.marker) }
            controller.removeAllUserScripts()
            others.forEach(controller.addUserScript)
            addScript(to: controller)
        }
        let js = "window.__miraAdSkip && window.__miraAdSkip.configure(\(configJSON))"
        for webView in webViews {
            webView.evaluateJavaScript(js, in: nil, in: Self.world, completionHandler: nil)
        }
    }

    private var configJSON: String {
        let config: [String: Any] = [
            "youtube": isEnabled && isOn(.youtube),
            "cookies": isEnabled && isOn(.cookies),
            "allowed": Array(SitePermissions.shared.blockerAllowed),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: config),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

/// Engelleme listeleri. Yalnızca üçüncü taraf istekler engellenir: sitenin kendi içeriğine dokunulmaz.
enum BlockerRules {
    /// Listeler değişince artırılır; WebKit yeni listeyi derler.
    static let version = "v2"

    static var lists: [(BlockerCategory, String)] {
        [
            (.ads, encode(domainRules(unique(adDomains)) + cosmeticRules(adSelectors) + youtubeCosmetic)),
            (.trackers, encode(domainRules(unique(trackerDomains).filter { !adDomains.contains($0) }) + [facebookPixel])),
            (.cookies, encode(cosmeticRules(cookieSelectors))),
        ]
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    private static func encode(_ rules: [[String: Any]]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private static func domainRules(_ domains: [String]) -> [[String: Any]] {
        domains.map { domain in
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            return [
                "trigger": ["url-filter": "^https?://([^/]+\\.)?\(escaped)[/:]", "load-type": ["third-party"]],
                "action": ["type": "block"],
            ]
        }
    }

    /// Sayfadaki seçicilere uyan öğeleri gizler (reklam kalınca boş kalan kutular).
    private static func cosmeticRules(_ selectors: [String], domains: [String]? = nil) -> [[String: Any]] {
        // Çok uzun tek seçici yerine 40'lık gruplar: biri hatalıysa tüm liste bozulmasın diye seçiciler sade tutuldu.
        stride(from: 0, to: selectors.count, by: 40).map { start in
            var trigger: [String: Any] = ["url-filter": ".*"]
            if let domains { trigger["if-domain"] = domains }
            return [
                "trigger": trigger,
                "action": ["type": "css-display-none", "selector": selectors[start..<min(start + 40, selectors.count)].joined(separator: ", ")],
            ]
        }
    }

    private static var youtubeCosmetic: [[String: Any]] {
        cosmeticRules([
            "#player-ads", "#masthead-ad", ".ytp-ad-overlay-container", ".ytp-ad-image-overlay",
            "ytd-ad-slot-renderer", "ytd-in-feed-ad-layout-renderer", "ytd-display-ad-renderer",
            "ytd-promoted-sparkles-web-renderer", "ytd-promoted-video-renderer", "ytd-companion-slot-renderer",
            "ytd-action-companion-ad-renderer", "ytd-banner-promo-renderer", "ytd-statement-banner-renderer",
            "ytd-search-pyv-renderer", "ytd-video-masthead-ad-v3-renderer", "ytd-primetime-promo-renderer",
            "ytm-promoted-sparkles-web-renderer", "ytm-companion-ad-renderer",
        ], domains: ["*youtube.com"])
    }

    private static let facebookPixel: [String: Any] = [
        "trigger": ["url-filter": "connect\\.facebook\\.net/.*/fbevents", "load-type": ["third-party"]],
        "action": ["type": "block"],
    ]

    static let adDomains = [
        // Google reklam ağı
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com",
        "googletagservices.com", "pagead2.googlesyndication.com",
        // Büyük reklam borsaları ve ağları
        "amazon-adsystem.com", "adnxs.com", "adsrvr.org", "criteo.com", "criteo.net", "pubmatic.com",
        "rubiconproject.com", "openx.net", "casalemedia.com", "indexww.com", "advertising.com",
        "yieldmo.com", "sharethrough.com", "smartadserver.com", "adform.net", "bidswitch.net",
        "teads.tv", "media.net", "revcontent.com", "mgid.com", "popads.net", "propellerads.com",
        "taboola.com", "outbrain.com", "zemanta.com", "triplelift.com", "3lift.com", "sovrn.com",
        "lijit.com", "gumgum.com", "33across.com", "adtech.de", "adition.com", "yieldlab.net",
        "spotxchange.com", "spotx.tv", "springserve.com", "smaato.net", "inmobi.com", "applovin.com",
        "unityads.unity3d.com", "adcolony.com", "vungle.com", "chartboost.com", "mopub.com",
        "contextweb.com", "districtm.io", "emxdgt.com", "sonobi.com", "synacor.com", "undertone.com",
        "conversantmedia.com", "adroll.com", "perfectaudience.com", "steelhousemedia.com",
        "quantcount.com", "rhythmone.com", "1rx.io", "unrulymedia.com", "tremorhub.com",
        "yahoo-ads.com", "ads.yahoo.com", "adtechus.com", "serving-sys.com", "flashtalking.com",
        "innovid.com", "extremereach.io", "adsafeprotected.com", "moatads.com", "doubleverify.com",
        "adhigh.net", "adkernel.com", "admixer.net", "adocean.pl", "adriver.ru", "adskeeper.com",
        "adsterra.com", "adtelligent.com", "adxpremium.services", "bidr.io", "bidtellect.com",
        "carbonads.com", "buysellads.com", "connatix.com", "exoclick.com", "exosrv.com",
        "juicyads.com", "trafficjunky.net", "trafficstars.com", "hilltopads.net", "clickadu.com",
        "popcash.net", "onclkds.com", "adcash.com", "zedo.com", "infolinks.com", "kontera.com",
        "vibrantmedia.com", "nativo.com", "plista.com", "ligatus.com", "seedtag.com", "teads.com",
        "primis.tech", "vidazoo.com", "aniview.com", "ex.co", "playwire.com", "freestar.io",
        "ezoic.net", "ezodn.com", "mediavine.com", "adthrive.com", "monumetric.com", "sortable.com",
        "pubnation.com", "venatusmedia.com", "nitropay.com", "adinplay.com", "setupad.net",
        "ads.twitter.com", "ads-twitter.com", "ads.linkedin.com", "ads.reddit.com", "ads.tiktok.com",
        "ads.pinterest.com", "an.facebook.com", "amazon-adsystem.co.uk", "aax.amazon-adsystem.com",
        "ad.gt", "admatic.com.tr", "reklamstore.com", "reklamaction.com", "adhood.com",
        "medyanet.net", "admost.com", "ad.yieldmanager.com", "adsymptotic.com", "dianomi.com",
    ]

    static let trackerDomains = [
        "google-analytics.com", "analytics.google.com", "googletagmanager.com", "stats.g.doubleclick.net",
        "scorecardresearch.com", "quantserve.com", "hotjar.com", "hotjar.io", "clarity.ms",
        "bat.bing.com", "analytics.tiktok.com", "analytics.twitter.com", "static.ads-twitter.com",
        "px.ads.linkedin.com", "snap.licdn.com", "ct.pinterest.com", "sc-static.net", "tr.snapchat.com",
        "mixpanel.com", "amplitude.com", "heapanalytics.com", "segment.io", "segment.com",
        "fullstory.com", "mouseflow.com", "crazyegg.com", "luckyorange.com", "inspectlet.com",
        "smartlook.com", "logrocket.com", "newrelic.com", "nr-data.net", "chartbeat.com",
        "chartbeat.net", "parsely.com", "comscore.com", "nielsen.com", "imrworldwide.com",
        "krxd.net", "bluekai.com", "demdex.net", "omtrdc.net", "everesttech.net", "exelator.com",
        "rlcdn.com", "liveramp.com", "agkn.com", "tapad.com", "adsymptotic.com", "crwdcntrl.net",
        "lotame.com", "eyeota.net", "id5-sync.com", "33across.com", "bounceexchange.com",
        "app-measurement.com", "appsflyer.com", "adjust.com", "kochava.com",
        "mc.yandex.ru", "top-fwz1.mail.ru", "counter.yadro.ru",
        "statcounter.com", "histats.com", "clicky.com", "woopra.com", "kissmetrics.com",
        "hs-analytics.net",
        "track.hubspot.com", "mktoresp.com", "marketo.net",
        "matomo.cloud", "cloudflareinsights.com",
        "doubleclick.com", "adsymptotic.com", "iplogger.org",
    ]

    /// Sitelerin içine gömülen reklam kutuları için yaygın ve güvenli seçiciler.
    static let adSelectors = [
        "ins.adsbygoogle", ".adsbygoogle", "[id^=\"google_ads_iframe\"]", "[id^=\"div-gpt-ad\"]",
        "div[data-google-query-id]", "iframe[src*=\"doubleclick.net\"]",
        "iframe[src*=\"googlesyndication.com\"]", "iframe[id^=\"google_ads_\"]",
        "[id^=\"taboola-\"]", ".trc_related_container", ".OUTBRAIN", "div[data-widget-id^=\"AR_\"]",
        "[id^=\"rcjsload_\"]", ".mgbox", "[id^=\"ezoic-pub-ad\"]", ".ezoic-ad", "[id^=\"adngin-\"]",
        "div[id^=\"AdThrive_\"]", ".adthrive-ad", ".mv-ad-box", "[data-ad-slot]", "[data-adunit]",
        "amp-ad", "amp-embed[type=\"taboola\"]", "a[href*=\"doubleclick.net/\"]",
        "a[href^=\"https://ad.doubleclick.net/\"]", ".carbonads", "#carbonads",
    ]

    /// Yaygın çerez onayı sağlayıcılarının pencereleri.
    static let cookieSelectors = [
        "#onetrust-consent-sdk", "#onetrust-banner-sdk", ".onetrust-pc-dark-filter",
        "#CybotCookiebotDialog", "#CybotCookiebotDialogBodyUnderlay", "#cookiebanner",
        ".cc-window", ".cc-banner", "#cookie-law-info-bar", ".cli-modal-backdrop",
        "#didomi-host", "#didomi-popup", ".qc-cmp2-container", "#qc-cmp2-container",
        "#usercentrics-root", "#truste-consent-track", "#truste-consent-content",
        ".truste_overlay", ".truste_box_overlay", ".fc-consent-root", "#cmpbox", "#cmpbox2",
        ".cmpboxBG", "[id^=\"sp_message_container\"]", "#cookie-notice", ".cookie-notice-container",
        "#cookieConsent", "#cookie-consent", ".cookie-consent-banner", "#gdpr-cookie-message",
        "#moove_gdpr_cookie_info_bar", ".iubenda-cs-container", "#iubenda-cs-banner",
        "#termly-code-snippet-support", ".osano-cm-window", ".klaro", "#cookiescript_injected",
        "#CookieReportsPanel", ".evidon-banner", "#_evidon_banner", "#borlabs-cookie",
        "#cmplz-cookiebanner-container", ".cmplz-cookiebanner", "#axeptio_overlay",
        "#tarteaucitronRoot", "#cookie-banner", ".cookie-banner",
    ]

    /// YouTube reklamlarını sessizce atlar; çerez pencereleri gizlendiyse sayfanın kaydırma kilidini açar.
    static let script = """
    (() => {
      if (window.__miraAdSkip) return;
      let cfg = window.__miraBlockerConfig || { youtube: true, cookies: false, allowed: [] };
      const host = location.hostname;
      const allowedHere = () => (cfg.allowed || []).some(h => host === h || host.endsWith('.' + h));
      const isYouTube = /(^|\\.)youtube\\.com$/.test(host);
      let mutedByMira = false;

      const skipYouTubeAd = () => {
        if (!cfg.youtube || allowedHere()) return;
        const player = document.querySelector('.html5-video-player');
        if (!player) return;
        const video = player.querySelector('video');
        const inAd = player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting');
        if (inAd) {
          if (video) {
            if (!video.muted) { video.muted = true; mutedByMira = true; }
            if (isFinite(video.duration) && video.duration > 0 && video.currentTime < video.duration - 0.2) {
              video.currentTime = video.duration;
            }
          }
          const skip = player.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, .ytp-ad-skip-button-slot button');
          if (skip) skip.click();
        } else if (mutedByMira && video) {
          // Reklam bitti: asıl video kullanıcının ses ayarıyla devam etsin.
          video.muted = false;
          mutedByMira = false;
        }
      };

      const lockClasses = ['didomi-popup-open', 'qc-cmp-ui-showing', 'sp-message-open', 'cli-barmodal-open', 'cookiebanner-open', 'iubenda-cs-open'];
      const unlockScroll = () => {
        if (!cfg.cookies || allowedHere()) return;
        for (const el of [document.documentElement, document.body]) {
          if (!el) continue;
          lockClasses.forEach(c => el.classList.remove(c));
          if (el.style && el.style.overflow === 'hidden' && document.querySelector('#onetrust-consent-sdk, #CybotCookiebotDialog, #didomi-host, .qc-cmp2-container, [id^="sp_message_container"], #usercentrics-root')) {
            el.style.overflow = '';
          }
        }
      };

      if (isYouTube) setInterval(skipYouTubeAd, 250);
      let checks = 0;
      const cookieTimer = setInterval(() => {
        unlockScroll();
        if (++checks > 20) clearInterval(cookieTimer);
      }, 500);

      window.__miraAdSkip = {
        configure(next) {
          cfg = next;
          if (!cfg.youtube && mutedByMira) {
            const v = document.querySelector('.html5-video-player video');
            if (v) v.muted = false;
            mutedByMira = false;
          }
          unlockScroll();
        },
      };
    })();
    """
}
