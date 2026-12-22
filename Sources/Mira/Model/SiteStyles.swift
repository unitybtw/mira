import WebKit

/// Sitelere uygulanan görünüm ayarları:
/// - Karanlık mod (Opera ve Brave'deki "gece modu" gibi): açık renkli siteler tersine çevrilip koyulaştırılır.
/// - Öğe silme (Arc'taki "Zap"): sayfada tıklanan öğe o sitede bir daha gösterilmez.
/// - Boost (Arc'taki gibi): siteye özel yazı tipi, renk tonu ve kendi CSS'in.
@MainActor
final class SiteStyles: NSObject, ObservableObject {
    static let shared = SiteStyles()
    static let world = WKContentWorld.world(name: "MiraStyles")

    enum DarkMode: String { case on, off }

    struct Boost: Codable, Equatable {
        /// Yazı tipi anahtarı (BoostFonts.all); boş = sitenin kendi yazı tipi.
        var font = ""
        /// Sayfaya uygulanan renk (ton, derece).
        var hue = 0.0
        /// Renk yoğunluğu 0…1; 0 = renk yok.
        var tint = 0.0
        var css = ""
        /// Arc'taki gibi Boost'u silmeden geçici olarak kapatmak için.
        var isEnabled = true

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            font = try c.decodeIfPresent(String.self, forKey: .font) ?? ""
            hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 0
            tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0
            css = try c.decodeIfPresent(String.self, forKey: .css) ?? ""
            isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        }

        var hasColor: Bool { tint > 0.01 }
        var isActive: Bool { !font.isEmpty || hasColor || !css.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Boost'ta seçilebilen yazı tipleri: anahtar, görünen ad, CSS font-family.
    static let fonts: [(key: String, name: String, family: String)] = [
        ("", "Site", ""),
        ("system", "SF Pro", "-apple-system, \"SF Pro Text\", system-ui, sans-serif"),
        ("serif", "New York", "\"New York\", ui-serif, Georgia, serif"),
        ("rounded", "Rounded", "ui-rounded, \"SF Pro Rounded\", system-ui, sans-serif"),
        ("mono", "SF Mono", "ui-monospace, \"SF Mono\", Menlo, monospace"),
        ("avenir", "Avenir", "\"Avenir Next\", Avenir, sans-serif"),
        ("helvetica", "Helvetica", "\"Helvetica Neue\", Helvetica, Arial, sans-serif"),
        ("georgia", "Georgia", "Georgia, serif"),
        ("futura", "Futura", "Futura, \"Trebuchet MS\", sans-serif"),
        ("gill", "Gill Sans", "\"Gill Sans\", \"Gill Sans MT\", sans-serif"),
        ("palatino", "Palatino", "Palatino, \"Palatino Linotype\", serif"),
        ("didot", "Didot", "Didot, \"Bodoni 72\", serif"),
        ("typewriter", "Typewriter", "\"American Typewriter\", \"Courier New\", monospace"),
    ]

    /// Tüm açık renkli siteleri otomatik koyulaştır.
    @Published var darkEverywhere: Bool {
        didSet { defaults.set(darkEverywhere, forKey: "mira.site.darkAll"); refresh() }
    }
    /// Siteye özel karanlık mod tercihi (genel ayarı ezer).
    @Published private(set) var darkSites: [String: DarkMode]
    /// Siteye göre gizlenen öğelerin CSS seçicileri.
    @Published private(set) var zapped: [String: [String]]
    /// Siteye göre Boost ayarları.
    @Published private(set) var boosts: [String: Boost]
    private var reinstallTask: Task<Void, Never>?

    private let defaults = UserDefaults.standard
    private let controllers = NSHashTable<WKUserContentController>.weakObjects()
    private let webViews = NSHashTable<WKWebView>.weakObjects()
    private static let marker = "/*mira-site-styles*/"

    private override init() {
        darkEverywhere = defaults.bool(forKey: "mira.site.darkAll")
        darkSites = (defaults.dictionary(forKey: "mira.site.dark") as? [String: String] ?? [:])
            .compactMapValues(DarkMode.init(rawValue:))
        zapped = defaults.dictionary(forKey: "mira.site.zap") as? [String: [String]] ?? [:]
        boosts = (defaults.data(forKey: "mira.site.boost")).flatMap { try? JSONDecoder().decode([String: Boost].self, from: $0) } ?? [:]
        super.init()
    }

    // MARK: Sorgular

    func isDark(for host: String) -> Bool {
        switch darkSites[SitePermissions.key(host)] {
        case .on: true
        case .off: false
        case nil: darkEverywhere
        }
    }

    func zappedCount(for host: String) -> Int { zapped[SitePermissions.key(host)]?.count ?? 0 }

    func boost(for host: String) -> Boost { boosts[SitePermissions.key(host)] ?? Boost() }

    /// Boost değişince açık sayfa anında güncellenir; yeni sayfalar için betik biraz bekleyip yenilenir (yazarken her harfte değil).
    func setBoost(_ boost: Boost, for host: String) {
        let key = SitePermissions.key(host)
        boosts[key] = boost.isActive || !boost.isEnabled ? boost : nil
        if let data = try? JSONEncoder().encode(boosts) { defaults.set(data, forKey: "mira.site.boost") }
        applyLive()
        reinstallTask?.cancel()
        reinstallTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.reinstallScripts()
        }
    }

    // MARK: Değişiklikler

    func setDark(_ enabled: Bool, for host: String) {
        let key = SitePermissions.key(host)
        // Genel ayarla aynıysa ayrıca saklanmaz.
        darkSites[key] = enabled == darkEverywhere ? nil : (enabled ? .on : .off)
        defaults.set(darkSites.mapValues(\.rawValue), forKey: "mira.site.dark")
        refresh()
    }

    func addZap(_ selector: String, for host: String) {
        let key = SitePermissions.key(host)
        var list = zapped[key] ?? []
        guard !list.contains(selector) else { return }
        list.append(selector)
        zapped[key] = list
        saveZaps()
    }

    func clearZaps(for host: String) {
        zapped[SitePermissions.key(host)] = nil
        saveZaps()
        refresh()
    }

    private func saveZaps() {
        defaults.set(zapped, forKey: "mira.site.zap")
        // Yeni açılan sayfalar için betik güncellenir; açık sayfadaki öğe zaten gizlendi.
        reinstallScripts()
    }

    // MARK: Sayfalara uygulama

    /// Her gezinmede çağrılır: betik o sekmeye bir kez kurulur.
    func attach(to webView: WKWebView) {
        webViews.add(webView)
        let controller = webView.configuration.userContentController
        guard !controllers.contains(controller) else { return }
        controllers.add(controller)
        controller.add(self, contentWorld: Self.world, name: "miraZap")
        install(on: controller)
    }

    private func install(on controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: Self.marker + "\nwindow.__miraStylesConfig = \(configJSON);\n" + Self.script,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world))
    }

    /// Kullanıcı betikleri tek tek kaldırılamadığı için hepsi kaldırılıp bizimki güncellenerek geri eklenir.
    private func reinstallScripts() {
        for controller in controllers.allObjects {
            let others = controller.userScripts.filter { !$0.source.hasPrefix(Self.marker) }
            controller.removeAllUserScripts()
            others.forEach(controller.addUserScript)
            install(on: controller)
        }
    }

    /// Ayar değişince açık sayfalar yeniden yüklenmeden güncellenir.
    private func refresh() {
        reinstallScripts()
        applyLive()
    }

    private func applyLive() {
        let js = "window.__miraStyles && window.__miraStyles.apply(\(configJSON))"
        for webView in webViews.allObjects {
            webView.evaluateJavaScript(js, in: nil, in: Self.world, completionHandler: nil)
        }
    }

    private var configJSON: String {
        let config: [String: Any] = [
            "darkAll": darkEverywhere,
            "dark": darkSites.mapValues(\.rawValue),
            "zap": zapped,
            "boost": boosts.filter(\.value.isEnabled).mapValues { boost -> [String: Any] in
                [
                    "font": Self.fonts.first { $0.key == boost.font }?.family ?? "",
                    "hue": boost.hue, "tint": boost.hasColor ? boost.tint : 0, "css": boost.css,
                ]
            },
        ]
        let data = (try? JSONSerialization.data(withJSONObject: config)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Öğe silme

    /// Sayfada öğe seçme modunu açar; tıklanan öğe gizlenir ve hatırlanır.
    func startZapping(in tab: BrowserTab) {
        attach(to: tab.webView)
        let bootstrap = "if (!window.__miraStyles) { window.__miraStylesConfig = \(configJSON);\n\(Self.script)\n}\nwindow.__miraStyles && window.__miraStyles.pick();"
        tab.webView.evaluateJavaScript(bootstrap, in: nil, in: Self.world, completionHandler: nil)
    }

    private static let script = #"""
    (() => {
      if (window.__miraStyles) return;
      const key = (h) => h.toLowerCase().replace(/^www\./, '');
      let config = window.__miraStylesConfig || {};
      let darkStyle = null, zapStyle = null, boostStyle = null;
      const setDarkFlag = (on) => {
        if (!document.documentElement) return;
        if (on) document.documentElement.setAttribute('data-mira-dark', '');
        else document.documentElement.removeAttribute('data-mira-dark');
      };

      const DARK_CSS = `
        html { filter: invert(0.92) hue-rotate(180deg) !important; background: #fff !important; }
        img, video, picture, canvas, iframe, embed, object, svg image,
        [style*="background-image"], [role="img"] { filter: invert(1) hue-rotate(180deg) !important; }
        img[src*=".svg"], img[src*="logo"], img[src*="icon"] { filter: none !important; }
      `;

      function root() { return document.head || document.documentElement; }

      function pageIsAlreadyDark() {
        const pick = (el) => el && getComputedStyle(el).backgroundColor;
        const parse = (c) => { const m = (c || '').match(/\d+(\.\d+)?/g); return m ? m.map(Number) : null; };
        for (const el of [document.body, document.documentElement]) {
          const c = parse(pick(el));
          if (c && (c.length < 4 || c[3] > 0.5)) return (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) < 110;
        }
        return matchMedia('(prefers-color-scheme: dark)').matches && document.querySelector('meta[name="color-scheme"][content*="dark"]') !== null;
      }

      function applyDark() {
        const host = key(location.hostname);
        const pref = (config.dark || {})[host];
        const wanted = pref === 'on' || (pref !== 'off' && config.darkAll);
        if (!wanted) { if (darkStyle) { darkStyle.remove(); darkStyle = null; } setDarkFlag(false); return; }
        const targetRoot = root();
        if (!targetRoot) return;
        if (!darkStyle) {
          darkStyle = document.createElement('style');
          darkStyle.textContent = DARK_CSS;
        }
        if (!darkStyle.isConnected) targetRoot.appendChild(darkStyle);
        setDarkFlag(true);
        // Genel ayarla açıldıysa ve site zaten koyuysa geri alınır (yalnızca açıkça istenen sitede zorlanır).
        if (pref !== 'on') {
          const check = () => {
            darkStyle && darkStyle.remove();
            setDarkFlag(false);
            const dark = pageIsAlreadyDark();
            const r = root();
            if (!dark && darkStyle && r) { r.appendChild(darkStyle); setDarkFlag(true); }
          };
          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', check, { once: true });
          else check();
        }
      }

      function applyZaps() {
        const list = (config.zap || {})[key(location.hostname)] || [];
        if (!list.length) { if (zapStyle) { zapStyle.remove(); zapStyle = null; } return; }
        const targetRoot = root();
        if (!targetRoot) return;
        if (!zapStyle) zapStyle = document.createElement('style');
        zapStyle.textContent = list.map(s => s + '{display:none !important}').join('\n');
        if (!zapStyle.isConnected) targetRoot.appendChild(zapStyle);
      }

      function applyBoost() {
        const b = (config.boost || {})[key(location.hostname)];
        if (!b) { if (boostStyle) { boostStyle.remove(); boostStyle = null; } return; }
        const targetRoot = root();
        if (!targetRoot) return;
        let css = '';
        // Renk: sayfanın üstüne "color" karışımlı ince bir katman (Arc'taki Boost rengi gibi).
        // Karanlık modun tersine çevirme + 180° döndürmesi tonu korur; ayrıca düzeltme gerekmez.
        if (b.tint > 0) {
          const hue = Math.round(b.hue), alpha = Math.min(0.85, b.tint * 0.85).toFixed(3);
          css += 'html::after { content: ""; position: fixed; inset: 0; pointer-events: none; z-index: 2147483646;'
               + ' background: hsl(' + hue + ' 85% 52%); mix-blend-mode: color; opacity: ' + alpha + '; }\n';
        }
        if (b.font) {
          css += ':where(body, body *:not(code, pre, pre *, kbd, samp, i, svg, svg *, [class*="icon"], [class*="Icon"], [class*="material"], [class*="fa-"], [class*="glyph"])) { font-family: ' + b.font + ' !important; }\n';
        }
        css += b.css || '';
        if (!boostStyle) boostStyle = document.createElement('style');
        boostStyle.textContent = css;
        if (!boostStyle.isConnected) targetRoot.appendChild(boostStyle);
      }

      function apply(next) {
        if (next) config = next;
        if (!root()) {
          document.addEventListener('DOMContentLoaded', () => apply(), { once: true });
          return;
        }
        applyDark();
        applyZaps();
        applyBoost();
      }

      // ---- Öğe seçici (Zap) ----
      function selectorFor(el) {
        const stable = (c) => c && !/\d{3,}|^(is-|has-|active|hover|focus|open|selected|visible|hidden|css-)/i.test(c) && c.length < 40;
        if (el.id && /^[A-Za-z][\w-]{1,40}$/.test(el.id) && !/\d{3,}/.test(el.id)) return '#' + CSS.escape(el.id);
        const parts = [];
        let node = el;
        while (node && node.nodeType === 1 && node !== document.body && parts.length < 5) {
          let part = node.tagName.toLowerCase();
          if (node.id && /^[A-Za-z][\w-]{1,40}$/.test(node.id) && !/\d{3,}/.test(node.id)) {
            parts.unshift('#' + CSS.escape(node.id));
            break;
          }
          const classes = [...node.classList].filter(stable).slice(0, 2);
          if (classes.length) part += '.' + classes.map(c => CSS.escape(c)).join('.');
          const parent = node.parentElement;
          if (parent) {
            const same = [...parent.children].filter(c => c.tagName === node.tagName);
            if (same.length > 1) part += ':nth-of-type(' + (same.indexOf(node) + 1) + ')';
          }
          parts.unshift(part);
          const candidate = parts.join(' > ');
          try { if (document.querySelectorAll(candidate).length === 1) return candidate; } catch (e) {}
          node = parent;
        }
        return parts.join(' > ');
      }

      let picking = null;
      function pick() {
        if (picking) return;
        const box = document.createElement('div');
        box.style.cssText = 'position:fixed;z-index:2147483646;pointer-events:none;border-radius:6px;background:rgba(255,69,58,.14);box-shadow:0 0 0 2px #ff453a;transition:all .12s ease;display:none';
        const banner = document.createElement('div');
        banner.textContent = 'Click the element you want to hide. Press Esc when done.';
        banner.style.cssText = 'position:fixed;z-index:2147483647;top:14px;left:50%;transform:translateX(-50%);padding:8px 14px;border-radius:999px;background:rgba(28,28,30,.88);color:#fff;font:500 13px -apple-system,system-ui;box-shadow:0 6px 20px rgba(0,0,0,.25);pointer-events:none;backdrop-filter:blur(12px)';
        document.documentElement.append(box, banner);
        let target = null;
        const move = (e) => {
          const el = document.elementFromPoint(e.clientX, e.clientY);
          if (!el || el === document.documentElement || el === document.body) { box.style.display = 'none'; target = null; return; }
          target = el;
          const r = el.getBoundingClientRect();
          Object.assign(box.style, { display: 'block', left: r.left + 'px', top: r.top + 'px', width: r.width + 'px', height: r.height + 'px' });
        };
        const block = (e) => { e.preventDefault(); e.stopPropagation(); e.stopImmediatePropagation(); };
        const click = (e) => {
          block(e);
          if (!target) return;
          const el = target;
          const selector = selectorFor(el);
          el.style.transition = 'opacity .25s ease, transform .25s ease';
          el.style.opacity = '0';
          el.style.transform = 'scale(.96)';
          setTimeout(() => { el.style.setProperty('display', 'none', 'important'); }, 260);
          box.style.display = 'none';
          try { window.webkit.messageHandlers.miraZap.postMessage({ selector }); } catch (err) {}
        };
        const key = (e) => { if (e.key === 'Escape') { block(e); stop(); } };
        const stop = () => {
          removeEventListener('mousemove', move, true);
          removeEventListener('click', click, true);
          removeEventListener('mousedown', block, true);
          removeEventListener('mouseup', block, true);
          removeEventListener('keydown', key, true);
          box.remove(); banner.remove();
          picking = null;
        };
        addEventListener('mousemove', move, true);
        addEventListener('click', click, true);
        addEventListener('mousedown', block, true);
        addEventListener('mouseup', block, true);
        addEventListener('keydown', key, true);
        picking = stop;
      }

      window.__miraStyles = { apply, pick, stop: () => picking && picking() };
      apply();
    })();
    """#
}

extension SiteStyles: WKScriptMessageHandler {
    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let body = message.body as? [String: Any],
                  let selector = body["selector"] as? String, !selector.isEmpty else { return }
            // Gizli pencerede gizlenen öğeler diske (UserDefaults) yazılmaz.
            if message.webView?.configuration.websiteDataStore.isPersistent == false { return }
            // Site adı sayfadan gelen metinden değil çerçevenin gerçek kökeninden alınır.
            let host = message.frameInfo.securityOrigin.host
            guard !host.isEmpty else { return }
            SiteStyles.shared.addZap(selector, for: host)
        }
    }
}
