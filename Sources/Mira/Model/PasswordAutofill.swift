import AppKit
import SwiftUI
import WebKit

/// Sayfaya kaydedilmeyi bekleyen giriş bilgisi (adres çubuğunun altındaki "Şifre kaydedilsin mi?" kartı).
struct PendingPassword: Identifiable, Equatable {
    let id = UUID()
    let host: String
    let username: String
    let password: String
    let isUpdate: Bool
}

/// Giriş formlarını bulur, alana küçük bir anahtar düğmesi koyar, Touch ID'den sonra doldurur
/// ve gönderilen yeni şifreleri kaydetmeyi önerir. Sayfa betiği ayrı bir dünyada çalışır;
/// sitenin kendi kodu şifrelere ya da bu betiğe erişemez.
@MainActor
final class PasswordAutofill: NSObject {
    static let shared = PasswordAutofill()
    static let world = WKContentWorld.world(name: "MiraPasswords")

    weak var store: BrowserStore?
    private let controllers = NSHashTable<WKUserContentController>.weakObjects()
    private var lastSubmit: (host: String, password: String, date: Date)?

    func attach(to webView: WKWebView) {
        let controller = webView.configuration.userContentController
        guard !controllers.contains(controller) else { return }
        controllers.add(controller)
        controller.add(self, contentWorld: Self.world, name: "miraPasswords")
        controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: false, in: Self.world))
    }

    private func tab(for webView: WKWebView?) -> BrowserTab? {
        guard let webView else { return nil }
        return store?.tabs.first { $0.webView === webView } ?? MiniWindows.shared.tab(containing: webView)
    }

    // MARK: Sayfadan gelenler

    fileprivate func handle(_ body: [String: Any], frame: WKFrameInfo, webView: WKWebView?) {
        guard let type = body["type"] as? String, let webView else { return }
        let origin = frame.securityOrigin
        let host = origin.host
        // Yalnızca güvenli sayfalarda (ve yerel geliştirmede) şifre doldurulur ya da kaydedilir.
        guard !host.isEmpty, origin.protocol == "https" || host == "localhost" || host == "127.0.0.1" else { return }

        switch type {
        case "forms":
            let vault = PasswordVault.shared
            let count = vault.savedCount(for: host)
            let isNew = body["isNew"] as? Bool ?? false
            guard count > 0 || isNew else { return }
            webView.callAsyncJavaScript("window.__miraPw && window.__miraPw.enable(count)", arguments: ["count": count],
                                        in: frame, in: Self.world, completionHandler: nil)

        case "menu":
            // Menü, kullanıcının tıkladığı anahtar düğmesinin hemen altında açılır; yer kasa açılmadan alınır.
            guard let window = webView.window else { return }
            let point = webView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            let isNew = body["isNew"] as? Bool ?? false
            Task { @MainActor [weak webView] in
                await PasswordVault.shared.loadInBackground()
                guard let webView, webView.window != nil else { return }
                self.showMenu(host: host, isNew: isNew, at: point, frame: frame, webView: webView)
            }

        case "submit":
            guard let password = body["password"] as? String, !password.isEmpty else { return }
            let username = (body["username"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            Task { @MainActor [weak webView] in
                guard let webView else { return }
                await self.capture(host: host, username: username, password: password, webView: webView)
            }

        default:
            break
        }
    }

    private func capture(host: String, username: String, password: String, webView: WKWebView) async {
        let vault = PasswordVault.shared
        guard vault.offersToSave, !vault.isNeverSaved(host), let tab = tab(for: webView), !tab.isPrivate else { return }
        // Aynı gönderim birkaç olaydan (tıklama, Enter, submit) gelebilir.
        if let last = lastSubmit, last.host == host, last.password == password, Date().timeIntervalSince(last.date) < 5 { return }
        lastSubmit = (host, password, Date())
        // Anahtar Zinciri arka planda okunur; kasa açılamazsa kaydetme önerilmez.
        guard await vault.loadInBackground() else { return }
        let kind = vault.kind(host: host, username: username, password: password)
        guard kind != .same else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.84)) {
            tab.pendingPassword = PendingPassword(host: PasswordVault.normalize(host), username: username,
                                                  password: password, isUpdate: kind == .update)
        }
    }

    // MARK: Menü

    private func showMenu(host: String, isNew: Bool, at point: NSPoint, frame: WKFrameInfo, webView: WKWebView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let matches = PasswordVault.shared.matches(for: host)

        if !matches.isEmpty {
            let header = NSMenuItem(title: "Mira Passwords", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for credential in matches.prefix(8) {
                // Şifre aynı sitenin başka bir adresinde kaydedildiyse o adres de yazılır.
                let name = credential.username.isEmpty ? "(no username)" : credential.username
                let isSameHost = credential.host == PasswordVault.normalize(host)
                let item = MenuAction(title: isSameHost ? name : "\(name) (\(credential.host))") { [weak self, weak webView] in
                    guard let webView else { return }
                    self?.fill(credential, frame: frame, webView: webView)
                }
                item.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)
                menu.addItem(item)
            }
        }
        if isNew {
            if !matches.isEmpty { menu.addItem(.separator()) }
            let suggestion = PasswordVault.generatePassword()
            let item = MenuAction(title: "Use Strong Password") { [weak self, weak webView] in
                guard let webView else { return }
                self?.fillGenerated(suggestion, frame: frame, webView: webView)
            }
            item.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)
            item.toolTip = suggestion
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction(title: "Manage Passwords…") { PasswordAutofill.openSettings() })

        menu.popUp(positioning: nil, at: NSPoint(x: point.x - 10, y: point.y + (webView.isFlipped ? 14 : -14)), in: webView)
    }

    private func fill(_ credential: Credential, frame: WKFrameInfo, webView: WKWebView) {
        let expectedSite = PasswordVault.site(of: credential.host)
        Task { @MainActor in
            guard await PasswordVault.shared.unlock(reason: "fill your password for \(credential.host)") else { return }
            // Doldururken canlı URL ve JS içindeki gerçek location.hostname yeniden doğrulanır;
            // WKFrameInfo anlık görüntüsü Touch ID sırasında sayfa değişmiş olsa bile güncel kalmaz.
            guard PasswordVault.site(of: frame.securityOrigin.host) == expectedSite else { return }
            if frame.isMainFrame {
                guard let liveURL = webView.committedURL, let liveHost = liveURL.host(),
                      (liveURL.scheme?.lowercased() == "https" || liveHost == "localhost" || liveHost == "127.0.0.1"),
                      PasswordVault.site(of: liveHost) == expectedSite else { return }
            }
            let filled = (try? await webView.callAsyncJavaScript(
                "return window.__miraPw ? window.__miraPw.fill(username, password, false, expectedSite) : false;",
                arguments: ["username": credential.username, "password": credential.password, "expectedSite": expectedSite],
                in: frame, contentWorld: Self.world
            )) as? Bool ?? false
            if filled {
                PasswordVault.shared.markUsed(credential)
            }
        }
    }

    private func fillGenerated(_ password: String, frame: WKFrameInfo, webView: WKWebView) {
        let expectedSite = PasswordVault.site(of: frame.securityOrigin.host)
        webView.callAsyncJavaScript("window.__miraPw && window.__miraPw.fill(null, password, true, expectedSite)",
                                    arguments: ["password": password, "expectedSite": expectedSite],
                                    in: frame, in: Self.world, completionHandler: nil)
        store?.showToast("Strong password filled; it's saved when you sign up", icon: "wand.and.stars")
    }

    static func openSettings() {
        SettingsOpener.shared.open(pane: "passwords")
    }

    // MARK: Sayfa betiği

    static let script = #"""
    (() => {
      if (window.__miraPw) return;
      const post = (m) => { try { webkit.messageHandlers.miraPasswords.postMessage(m); } catch (e) {} };
      const isVisible = (el) => {
        const r = el.getBoundingClientRect();
        if (r.width < 4 || r.height < 4) return false;
        const s = getComputedStyle(el);
        return s.visibility !== 'hidden' && s.display !== 'none' && s.opacity !== '0';
      };
      const USER_TYPES = ['text', 'email', 'tel', ''];
      const isUserField = (el) => el && el.tagName === 'INPUT' && USER_TYPES.includes((el.getAttribute('type') || '').toLowerCase())
        && !/search|captcha|otp|code|card|cvc/i.test((el.name || '') + ' ' + (el.id || '') + ' ' + (el.autocomplete || ''));
      const passwordFields = (scope) => [...(scope || document).querySelectorAll('input[type=password]')].filter(isVisible);

      function scopeOf(el) { return el.form || el.closest('form') || document; }
      function usernameFor(pw) {
        const scope = scopeOf(pw);
        const tagged = scope.querySelector('input[autocomplete~="username"], input[autocomplete~="email"]');
        if (tagged && isVisible(tagged)) return tagged;
        const inputs = [...scope.querySelectorAll('input')].filter(isVisible);
        for (let i = inputs.indexOf(pw) - 1; i >= 0; i--) if (isUserField(inputs[i])) return inputs[i];
        return null;
      }
      function isNewForm(pw) {
        const ac = (pw.autocomplete || '').toLowerCase();
        if (ac.includes('new-password')) return true;
        if (ac.includes('current-password')) return false;
        return passwordFields(scopeOf(pw)).length >= 2;
      }

      // Sayfada şifre alanı görülene kadar dinleyiciler hiçbir iş yapmadan döner: şifre formu olmayan
      // sayfalar (ve Speedometer gibi DOM'u sürekli değiştiren sayfalar) bu betikten etkilenmez.
      let seenPassword = false, announced = false;

      // Anahtar düğmesi: alanın sağ kenarında, kapalı gölge DOM içinde (site stilleri etkilemez).
      let enabled = false, chipHost = null, chip = null, target = null, hideTimer = null;
      function makeChip() {
        chipHost = document.createElement('mira-password');
        chipHost.style.cssText = 'all:initial;position:absolute;z-index:2147483647;display:none;';
        const root = chipHost.attachShadow({ mode: 'closed' });
        root.innerHTML = `<style>
          button{all:unset;box-sizing:border-box;width:24px;height:24px;border-radius:7px;display:grid;place-items:center;
            background:#0a84ff;box-shadow:0 1px 3px rgba(0,0,0,.25),inset 0 0 0 .5px rgba(255,255,255,.35);
            cursor:pointer;transition:transform .15s ease,opacity .15s ease;opacity:.92}
          button:hover{transform:scale(1.08);opacity:1}
          button:active{transform:scale(.94)}
          svg{width:13px;height:13px}
        </style><button title="Mira Passwords" aria-label="Mira Passwords"><svg viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="7.5" cy="15.5" r="4.5"/><path d="M10.7 12.3 20 3m-3 3 3 3m-6 0 3 3"/></svg></button>`;
        chip = root.querySelector('button');
        chip.addEventListener('mousedown', (e) => { e.preventDefault(); e.stopPropagation(); });
        chip.addEventListener('click', (e) => {
          e.preventDefault(); e.stopPropagation();
          if (!target) return;
          const pw = target.type === 'password' ? target : passwordFields(scopeOf(target))[0];
          post({ type: 'menu', isNew: pw ? isNewForm(pw) : false });
        });
        document.documentElement.appendChild(chipHost);
        // Kaydırma ve boyut dinleyicileri yalnızca düğme varken gerekir.
        window.addEventListener('scroll', place, { passive: true, capture: true });
        window.addEventListener('resize', place, { passive: true });
      }
      function place() {
        if (!chipHost || !target) return;
        const r = target.getBoundingClientRect();
        if (!isVisible(target)) { chipHost.style.display = 'none'; return; }
        const size = 24;
        chipHost.style.left = (window.scrollX + r.right - size - Math.min(8, (r.height - size) / 2 + 2)) + 'px';
        chipHost.style.top = (window.scrollY + r.top + (r.height - size) / 2) + 'px';
        chipHost.style.display = 'block';
      }
      function isLoginField(el) {
        if (!el || el.tagName !== 'INPUT') return false;
        if (el.type === 'password') return true;
        if (!isUserField(el)) return false;
        const pw = passwordFields(scopeOf(el))[0];
        return !!pw && usernameFor(pw) === el;
      }
      document.addEventListener('focusin', (e) => {
        const el = e.target;
        if (!el || el.tagName !== 'INPUT') return;
        // Sonradan gelen giriş/kayıt formları (tek sayfalık uygulamalar) odaklanınca yeniden bildirilir.
        if (el.type === 'password') seenPassword = true;
        if ((!announced || (!enabled && el.type === 'password' && isNewForm(el))) && (el.type === 'password' || isUserField(el))) {
          announced = false;
          scan();
        }
        if (!enabled || !isLoginField(el)) return;
        clearTimeout(hideTimer);
        if (!chipHost) makeChip();
        target = e.target;
        place();
      }, true);
      document.addEventListener('focusout', () => {
        clearTimeout(hideTimer);
        hideTimer = setTimeout(() => { if (chipHost && !isLoginField(document.activeElement)) chipHost.style.display = 'none'; }, 180);
      }, true);
      // React/Vue gibi kütüphaneler değeri görsün diye yerel ayarlayıcı ve olaylar kullanılır.
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      function setValue(el, value) {
        if (!el) return;
        el.focus();
        setter.call(el, value);
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      }

      // Gönderilen şifreyi yakala (form gönderimi, giriş düğmesi, Enter).
      function capture(from) {
        const fields = passwordFields(from ? scopeOf(from) : document).filter((f) => f.value);
        if (!fields.length) return;
        const pw = fields[fields.length - 1];
        const user = usernameFor(fields[0]);
        post({ type: 'submit', username: user ? user.value : '', password: pw.value });
      }
      document.addEventListener('submit', (e) => { if (seenPassword) capture(e.target); }, true);
      document.addEventListener('click', (e) => {
        if (!seenPassword) return;
        const button = e.target.closest && e.target.closest('button, input[type=submit], [role=button]');
        if (!button) return;
        const btnType = (button.getAttribute('type') || '').toLowerCase();
        const hint = ((button.getAttribute('aria-label') || '') + ' ' + (button.textContent || '') + ' ' + (button.className || '')).toLowerCase();
        if (btnType === 'reset') return;
        if (/(show|hide|reveal|toggle|eye|cancel|close|back|forgot|reset|göster|gizle|iptal|kapat|geri)/i.test(hint)) return;
        if (button.tagName === 'BUTTON' && btnType === 'button' && !/(sign\s?in|log\s?in|sign\s?up|continue|next|submit|create|register|giriş|devam|kayıt)/i.test(hint)) return;
        const scope = scopeOf(button);
        if (passwordFields(scope).some((f) => f.value)) capture(button);
      }, true);
      document.addEventListener('keydown', (e) => {
        if (!seenPassword || e.key !== 'Enter') return;
        if (e.target && e.target.tagName === 'INPUT' && isLoginField(e.target)) capture(e.target);
      }, true);

      function scan() {
        if (announced) return;
        const fields = passwordFields();
        if (!fields.length) return;
        seenPassword = true;
        announced = true;
        post({ type: 'forms', isNew: fields.some(isNewForm) });
      }
      // DOM izlenmez (her değişiklik için kayıt üretmek DOM'u yoğun kullanan sayfaları yavaşlatır):
      // form açılışta ve biraz sonra bir kez daha aranır; sonradan gelenler odaklanınca bulunur.
      scan();
      setTimeout(scan, 1500);
      setTimeout(scan, 4000);

      window.__miraPw = {
        enable(count) {
          enabled = true;
          const active = document.activeElement;
          if (isLoginField(active)) { if (!chipHost) makeChip(); target = active; place(); }
        },
        fill(username, password, isNew, expectedSite) {
          const host = (location.hostname || '').toLowerCase().replace(/^www\./, '');
          const isLocal = host === 'localhost' || host === '127.0.0.1' || host === '::1';
          if (location.protocol !== 'https:' && !isLocal) return false;
          if (expectedSite && host !== expectedSite && !host.endsWith('.' + expectedSite)) return false;
          if (!target || !target.isConnected) return false;
          const base = target.type === 'password' ? target : passwordFields(scopeOf(target))[0];
          if (!base || !base.isConnected) return false;
          const scope = scopeOf(base);
          if (username !== null && username !== undefined) {
            const user = usernameFor(base);
            if (user && username) setValue(user, username);
          }
          const fields = isNew ? passwordFields(scope) : [base];
          fields.forEach((f) => setValue(f, password));
          if (chipHost) chipHost.style.display = 'none';
          return true;
        }
      };
    })();
    """#
}

extension PasswordAutofill: WKScriptMessageHandler {
    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let body = message.body as? [String: Any] else { return }
            PasswordAutofill.shared.handle(body, frame: message.frameInfo, webView: message.webView)
        }
    }
}

/// Kapanışla çalışan menü öğesi.
final class MenuAction: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func run() { handler() }
}
