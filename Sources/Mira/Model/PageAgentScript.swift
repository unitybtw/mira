import WebKit

/// Yapay zekânın sayfayı okuması ve sayfada iş yapması için yalıtılmış dünyada çalışan betik.
/// Sayfanın kendi betikleri bu koda erişemez; numaralanan öğeler yalnızca bu dünyada tutulur.
@MainActor
enum PageAgentScript {
    static let world = WKContentWorld.world(name: "MiraAgent")

    /// Sayfanın özeti: başlık, adres, numaralı etkileşimli öğeler ve görünen metin.
    struct Snapshot: Decodable {
        let url: String
        let title: String
        let elements: String
        let count: Int
        let text: String
        let scrollY: Int
        let scrollHeight: Int
        let viewport: Int
    }

    /// Bir öğe hakkında risk denetimi için bilgi.
    struct ElementInfo: Decodable {
        let exists: Bool
        let label: String
        let kind: String
        let sensitive: Bool
        let inForm: Bool
        let formHasPassword: Bool
    }

    static func install(in webView: WKWebView) async {
        _ = try? await webView.callAsyncJavaScript(source + "\nreturn true;", contentWorld: world)
    }

    static func snapshot(of webView: WKWebView, maxElements: Int, maxText: Int) async -> Snapshot? {
        await install(in: webView)
        guard let raw = try? await webView.callAsyncJavaScript(
            "return window.__miraAgent.snapshot(maxElements, maxText);",
            arguments: ["maxElements": maxElements, "maxText": maxText], contentWorld: world) as? String
        else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: Data(raw.utf8))
    }

    /// Sohbet için sayfanın okunabilir metni (seçili metin varsa o da ayrıca gelir).
    static func readableText(of webView: WKWebView, maxText: Int) async -> (text: String, selection: String)? {
        await install(in: webView)
        guard let raw = try? await webView.callAsyncJavaScript(
            "return window.__miraAgent.readable(maxText);", arguments: ["maxText": maxText], contentWorld: world) as? String,
              let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: String] else { return nil }
        return (json["text"] ?? "", json["selection"] ?? "")
    }

    static func info(_ index: Int, in webView: WKWebView) async -> ElementInfo? {
        guard let raw = try? await webView.callAsyncJavaScript(
            "return window.__miraAgent.info(index);", arguments: ["index": index], contentWorld: world) as? String
        else { return nil }
        return try? JSONDecoder().decode(ElementInfo.self, from: Data(raw.utf8))
    }

    /// Eylemi uygular; sonucu kısa bir cümleyle döndürür.
    static func perform(_ action: String, index: Int?, text: String?, submit: Bool, in webView: WKWebView) async -> String {
        await install(in: webView)
        let arguments: [String: Any] = ["action": action, "index": index ?? 0, "text": text ?? "", "submit": submit]
        let result = try? await webView.callAsyncJavaScript(
            "return window.__miraAgent.act(action, index, text, submit);", arguments: arguments, contentWorld: world)
        return result as? String ?? "error: the page did not respond"
    }

    static func clearHighlights(in webView: WKWebView) {
        webView.evaluateJavaScript("window.__miraAgent && window.__miraAgent.clear()", in: nil, in: world, completionHandler: nil)
    }

    private static let source = #"""
    if (!window.__miraAgent) {
      const elements = [];
      const clean = (s, n) => (s || '').replace(/\s+/g, ' ').trim().slice(0, n);
      const SELECTOR = 'a[href],button,input:not([type=hidden]),textarea,select,summary,[role=button],[role=link],[role=tab],[role=menuitem],[role=checkbox],[role=radio],[role=switch],[role=option],[role=combobox],[role=searchbox],[role=textbox],[contenteditable=""],[contenteditable=true],[onclick]';

      function isVisible(el) {
        const r = el.getBoundingClientRect();
        if (r.width < 3 || r.height < 3) return false;
        const s = getComputedStyle(el);
        if (s.visibility === 'hidden' || s.display === 'none' || parseFloat(s.opacity) < 0.05) return false;
        return true;
      }

      function isSensitive(el) {
        const type = (el.getAttribute('type') || '').toLowerCase();
        const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
        const name = ((el.name || '') + ' ' + (el.id || '')).toLowerCase();
        return type === 'password' || ac.startsWith('cc-') || ac.includes('one-time-code') || ac.includes('current-password') || ac.includes('new-password')
          || /card.?number|cardnumber|cvc|cvv|iban|ssn|tckn|kimlik/.test(name);
      }

      function labelOf(el) {
        let text = el.getAttribute('aria-label') || '';
        if (!text && el.id) {
          const l = document.querySelector('label[for="' + CSS.escape(el.id) + '"]');
          if (l) text = l.innerText;
        }
        if (!text && (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA')) text = el.placeholder || el.title || el.name || '';
        if (!text) text = el.innerText || el.value || el.title || '';
        if (!text) { const img = el.querySelector('img[alt]'); if (img) text = img.alt; }
        return clean(text, 90);
      }

      function kindOf(el) {
        const tag = el.tagName.toLowerCase();
        const role = el.getAttribute('role');
        if (tag === 'a') return 'link';
        if (tag === 'input') {
          const type = (el.getAttribute('type') || 'text').toLowerCase();
          if (['submit', 'button', 'reset', 'image'].includes(type)) return 'button';
          if (type === 'checkbox' || type === 'radio') return type + (el.checked ? ' (checked)' : '');
          return 'input[' + type + ']';
        }
        if (tag === 'textarea') return 'textarea';
        if (tag === 'select') return 'select';
        if (el.isContentEditable) return 'editor';
        if (role) return role;
        return 'button';
      }

      function isSearchBox(el) {
        if (!['INPUT', 'TEXTAREA'].includes(el.tagName) && el.getAttribute('role') !== 'searchbox' && el.getAttribute('role') !== 'combobox') return false;
        const type = (el.getAttribute('type') || '').toLowerCase();
        const hints = [el.name, el.id, el.placeholder, el.getAttribute('aria-label'), el.getAttribute('role'), type].join(' ').toLowerCase();
        return type === 'search' || /\bq\b|search|query|ara\b|arama|bul\b/.test(hints);
      }

      function describe(el, i) {
        const kind = kindOf(el);
        const label = labelOf(el);
        if (isSensitive(el)) return '[' + i + '] ' + kind + ' "' + label + '" (sensitive: the user must fill this)';
        let line = '[' + i + '] ' + kind + (label ? ' "' + label + '"' : '');
        if (isSearchBox(el)) line += ' (search box)';
        if ((el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') && el.value && !kind.startsWith('checkbox') && !kind.startsWith('radio'))
          line += ' value="' + clean(el.value, 40) + '"';
        if (el.tagName === 'SELECT') {
          const opts = [...el.options].slice(0, 8).map(o => clean(o.text, 25));
          line += ' selected="' + clean(el.options[el.selectedIndex]?.text, 25) + '" options=' + JSON.stringify(opts);
        }
        if (el.tagName === 'A') {
          try {
            const u = new URL(el.href, location.href);
            line += ' → ' + (u.host === location.host ? '' : u.host) + clean(u.pathname + u.search, 50);
          } catch (e) {}
        }
        return line;
      }

      function snapshot(maxElements, maxText) {
        elements.length = 0;
        const lines = [];
        const seen = new Set();
        const vh = innerHeight;
        const candidates = [...document.querySelectorAll(SELECTOR)];
        // Önce ekranda görünenler, sonra hemen altındakiler.
        const scored = [];
        for (const el of candidates) {
          if (!isVisible(el)) continue;
          if (el.disabled) continue;
          const r = el.getBoundingClientRect();
          if (r.bottom < -vh * 0.25 || r.top > vh * 2) continue;
          // İç içe geçmiş etkileşimli öğelerden yalnızca dıştaki alınır.
          if (el.parentElement && el.parentElement.closest(SELECTOR) && el.tagName !== 'INPUT' && el.tagName !== 'SELECT' && el.tagName !== 'TEXTAREA') {
            const parent = el.parentElement.closest(SELECTOR);
            if (isVisible(parent)) continue;
          }
          const label = labelOf(el);
          const isField = ['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName) || el.isContentEditable;
          if (!label && !isField) continue;
          const key = el.tagName + '|' + label + '|' + (el.href || '');
          if (!isField && seen.has(key)) continue;
          seen.add(key);
          const inView = r.bottom > 0 && r.top < vh;
          scored.push({ el, order: inView ? 0 : 1, top: r.top });
        }
        scored.sort((a, b) => a.order - b.order || a.top - b.top);
        for (const item of scored.slice(0, maxElements)) {
          elements.push(item.el);
          lines.push(describe(item.el, elements.length));
        }
        return JSON.stringify({
          url: location.href, title: document.title,
          elements: lines.join('\n'), count: elements.length,
          text: visibleText(maxText),
          scrollY: Math.round(scrollY), scrollHeight: Math.round(document.documentElement.scrollHeight), viewport: vh
        });
      }

      /// Ekranda ve hemen altında görünen metin, sayfa düzenini bozmadan.
      function visibleText(maxText) {
        const root = document.querySelector('main, [role=main], article') || document.body;
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
          acceptNode(node) {
            const p = node.parentElement;
            if (!p || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
            if (p.closest('script,style,noscript,svg,nav,footer,[aria-hidden=true]')) return NodeFilter.FILTER_REJECT;
            return NodeFilter.FILTER_ACCEPT;
          }
        });
        let out = '', last = null, node;
        const vh = innerHeight;
        while ((node = walker.nextNode()) && out.length < maxText) {
          const p = node.parentElement;
          const r = p.getBoundingClientRect();
          if (r.bottom < -50 || r.top > vh * 2.5 || r.width === 0) continue;
          const block = p.closest('p,li,h1,h2,h3,h4,td,th,div,section,article,blockquote,pre,dd,dt,figcaption');
          if (last && block !== last) out += '\n';
          else if (out) out += ' ';
          out += clean(node.nodeValue, 400);
          last = block;
        }
        return out.replace(/\n{2,}/g, '\n').slice(0, maxText);
      }

      function readable(maxText) {
        const root = document.querySelector('article, main, [role=main]') || document.body;
        let text = (root.innerText || '').replace(/[ \t]+/g, ' ').replace(/\n\s*\n+/g, '\n').trim();
        if (text.length < 400 && root !== document.body) text = (document.body.innerText || '').replace(/\n\s*\n+/g, '\n').trim();
        return JSON.stringify({ text: text.slice(0, maxText), selection: clean(String(getSelection() || ''), 3000) });
      }

      function info(index) {
        const el = elements[index - 1];
        if (!el || !el.isConnected) return JSON.stringify({ exists: false, label: '', kind: '', sensitive: false, inForm: false, formHasPassword: false });
        const form = el.form || el.closest('form');
        return JSON.stringify({
          exists: true, label: labelOf(el), kind: kindOf(el), sensitive: isSensitive(el),
          inForm: !!form, formHasPassword: !!(form && form.querySelector('input[type=password]'))
        });
      }

      // Yapay zekânın dokunduğu öğe kısa bir ışıkla gösterilir.
      let marker = null;
      function highlight(el) {
        const r = el.getBoundingClientRect();
        if (!marker) {
          marker = document.createElement('div');
          marker.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;border-radius:8px;transition:all .25s cubic-bezier(.2,.8,.2,1),opacity .4s;box-shadow:0 0 0 2px #a78bfa,0 0 18px 4px rgba(167,139,250,.55);background:rgba(167,139,250,.12)';
          document.documentElement.appendChild(marker);
        }
        Object.assign(marker.style, { left: (r.left - 4) + 'px', top: (r.top - 4) + 'px', width: (r.width + 8) + 'px', height: (r.height + 8) + 'px', opacity: '1' });
        clearTimeout(marker._t);
        marker._t = setTimeout(() => { if (marker) marker.style.opacity = '0'; }, 1400);
      }
      function clear() { if (marker) { marker.remove(); marker = null; } }

      function setValue(el, value) {
        el.focus();
        if (el.isContentEditable) {
          document.execCommand('selectAll', false, null);
          document.execCommand('insertText', false, value);
          return;
        }
        const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      }

      function pressEnter(el) {
        const form = el.form || el.closest('form');
        let submitted = false;
        if (form) form.addEventListener('submit', () => { submitted = true; }, { once: true, capture: true });
        for (const type of ['keydown', 'keypress', 'keyup']) {
          el.dispatchEvent(new KeyboardEvent(type, { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true }));
        }
        if (form) setTimeout(() => {
          if (submitted) return;
          try { form.requestSubmit(); } catch (e) { try { form.submit(); } catch (e2) {} }
        }, 250);
      }

      function act(action, index, text, submit) {
        if (action === 'scroll_down' || action === 'scroll_up') {
          const before = scrollY;
          scrollBy({ top: (action === 'scroll_down' ? 1 : -1) * innerHeight * 0.8, behavior: 'instant' });
          return Math.abs(scrollY - before) < 5 ? 'could not scroll further' : 'scrolled';
        }
        const el = elements[index - 1];
        if (!el || !el.isConnected) return 'error: element [' + index + '] does not exist on the current page';
        el.scrollIntoView({ block: 'center', behavior: 'instant' });
        highlight(el);
        if (action === 'click') {
          // Yeni sekmede açılacak bağlantılar aynı sekmede açılsın; ajan takibi kaybetmesin.
          const link = el.closest('a');
          if (link && link.target && link.target !== '_self') link.removeAttribute('target');
          const r = el.getBoundingClientRect();
          const opts = { bubbles: true, cancelable: true, view: window, clientX: r.left + r.width / 2, clientY: r.top + r.height / 2 };
          el.dispatchEvent(new PointerEvent('pointerdown', opts));
          el.dispatchEvent(new MouseEvent('mousedown', opts));
          if (el.focus) el.focus();
          el.dispatchEvent(new PointerEvent('pointerup', opts));
          el.dispatchEvent(new MouseEvent('mouseup', opts));
          el.click();
          return 'clicked "' + labelOf(el) + '"';
        }
        if (action === 'type') {
          if (isSensitive(el)) return 'refused: this is a sensitive field (password or payment); the user must fill it';
          const fieldish = ['INPUT', 'TEXTAREA'].includes(el.tagName) || el.isContentEditable;
          if (!fieldish) {
            const inner = el.querySelector('input,textarea,[contenteditable=true]');
            if (!inner) return 'error: [' + index + '] is not a text field';
            setValue(inner, text);
            if (submit) pressEnter(inner);
          } else {
            setValue(el, text);
            if (submit) pressEnter(el);
          }
          return 'typed "' + clean(text, 60) + '"' + (submit ? ' and pressed Enter' : '');
        }
        if (action === 'select') {
          if (el.tagName !== 'SELECT') { el.click(); return 'clicked (not a select box)'; }
          const wanted = text.toLowerCase();
          const option = [...el.options].find(o => o.text.trim().toLowerCase() === wanted)
            || [...el.options].find(o => o.text.toLowerCase().includes(wanted) || o.value.toLowerCase() === wanted);
          if (!option) return 'error: no option "' + text + '"';
          el.value = option.value;
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
          return 'selected "' + clean(option.text, 40) + '"';
        }
        return 'error: unknown action';
      }

      window.__miraAgent = { snapshot, readable, info, act, clear };
    }
    """#
}
