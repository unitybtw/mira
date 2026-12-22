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
            "return await window.__miraAgent.act(action, index, text, submit);", arguments: arguments, contentWorld: world)
        return result as? String ?? "error: the page did not respond"
    }

    static func showCursor(in webView: WKWebView, label: String = "Thinking…") async {
        await install(in: webView)
        _ = try? await webView.callAsyncJavaScript(
            "window.__miraAgent && window.__miraAgent.present(label); return true;",
            arguments: ["label": label], contentWorld: world)
    }

    static func clearHighlights(in webView: WKWebView) {
        webView.evaluateJavaScript("window.__miraAgent && window.__miraAgent.clear()", in: nil, in: world, completionHandler: nil)
    }

    private static let source = #"""
    if (!window.__miraAgent || window.__miraAgent.v !== 2) {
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
        cursor.present('Thinking…');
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
        const innerField = el.querySelector && el.querySelector('input,textarea,[contenteditable=true]');
        const sensitive = isSensitive(el) || (!!innerField && isSensitive(innerField));
        return JSON.stringify({
          exists: true, label: labelOf(el), kind: kindOf(el), sensitive,
          inForm: !!form, formHasPassword: !!(form && form.querySelector('input[type=password]'))
        });
      }

      // =========================================================================
      // MIRA 3D ARTICULATED AI HAND CURSOR (Closed Shadow DOM, Zero CSS Leakage)
      // =========================================================================
      const wait = (ms) => new Promise((r) => setTimeout(r, ms));
      const reducedMotion = () => window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

      const cursor = (() => {
        let host = null;
        let root = null;
        let rig = null;
        let hand3d = null;
        let shadowEl = null;
        let idxFinger = null;
        let midFinger = null;
        let badge = null;
        let badgeText = null;
        let marker = null;
        let fxLayer = null;
        let curX = Math.round(innerWidth * 0.72);
        let curY = Math.round(innerHeight * 0.35);
        let visible = false;
        let fadeTimer = null;
        let runId = 0;

        const SVG_NS = 'http://www.w3.org/2000/svg';
        function svgEl(tag, attrs, parent) {
          const node = document.createElementNS(SVG_NS, tag);
          if (attrs) {
            for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, String(v));
          }
          if (parent) parent.appendChild(node);
          return node;
        }
        function htmlEl(tag, cls, parent) {
          const node = document.createElement(tag);
          if (cls) node.className = cls;
          if (parent) parent.appendChild(node);
          return node;
        }

        function buildHandSVG() {
          const svg = svgEl('svg', { viewBox: '0 0 64 72', width: 66, height: 74, fill: 'none' });
          const defs = svgEl('defs', null, svg);

          const gPalm = svgEl('radialGradient', { id: 'mPalm', cx: '38%', cy: '30%', r: '72%' }, defs);
          [['0%', '#FFFFFF'], ['52%', '#F1F3FA'], ['86%', '#D7DCEB'], ['100%', '#B4BDD8']].forEach(([o, c]) =>
            svgEl('stop', { offset: o, 'stop-color': c }, gPalm));

          const gFinger = svgEl('linearGradient', { id: 'mFinger', x1: '0%', y1: '0%', x2: '100%', y2: '100%' }, defs);
          [['0%', '#FFFFFF'], ['58%', '#ECEFF8'], ['100%', '#C2CBE4']].forEach(([o, c]) =>
            svgEl('stop', { offset: o, 'stop-color': c }, gFinger));

          const gShade = svgEl('linearGradient', { id: 'mShade', x1: '0%', y1: '0%', x2: '100%', y2: '0%' }, defs);
          [['0%', '#DCE1F0'], ['100%', '#B2BCD8']].forEach(([o, c]) =>
            svgEl('stop', { offset: o, 'stop-color': c }, gShade));

          const gCuff = svgEl('linearGradient', { id: 'mCuff', x1: '0%', y1: '0%', x2: '100%', y2: '100%' }, defs);
          [['0%', '#D6386E'], ['52%', '#FF9C78'], ['100%', '#7A36D1']].forEach(([o, c]) =>
            svgEl('stop', { offset: o, 'stop-color': c }, gCuff));

          const gSpec = svgEl('linearGradient', { id: 'mSpec', x1: '0%', y1: '0%', x2: '0%', y2: '100%' }, defs);
          svgEl('stop', { offset: '0%', 'stop-color': '#FFFFFF', 'stop-opacity': '0.95' }, gSpec);
          svgEl('stop', { offset: '100%', 'stop-color': '#FFFFFF', 'stop-opacity': '0' }, gSpec);

          // Sculpted 3D Wrist Cuff
          svgEl('path', { d: 'M21 56 C21 53 43 53 43 56 L45 64 C45 67 19 67 19 64 Z', fill: 'url(#mCuff)', stroke: 'rgba(18,16,32,0.28)', 'stroke-width': '0.7' }, svg);
          svgEl('ellipse', { cx: 32, cy: 56, rx: 11, ry: 2.6, fill: '#FFFFFF', 'fill-opacity': '0.35' }, svg);

          // Curled Ring & Pinky Fingers
          svgEl('rect', { x: 33, y: 27, width: 8.5, height: 17, rx: 4.25, fill: 'url(#mShade)', stroke: 'rgba(30,36,56,0.34)', 'stroke-width': '0.8' }, svg);
          svgEl('rect', { x: 40.5, y: 31, width: 7.8, height: 14.5, rx: 3.9, fill: 'url(#mShade)', stroke: 'rgba(30,36,56,0.34)', 'stroke-width': '0.8' }, svg);

          // Articulated Middle Finger
          const fMid = svgEl('g', { class: 'finger', id: 'f-mid' }, svg);
          svgEl('rect', { x: 25, y: 22, width: 9, height: 22, rx: 4.5, fill: 'url(#mFinger)', stroke: 'rgba(30,36,56,0.34)', 'stroke-width': '0.8' }, fMid);
          svgEl('rect', { x: 27, y: 24, width: 2.4, height: 10, rx: 1.2, fill: 'url(#mSpec)' }, fMid);

          // Sculpted 3D Palm
          svgEl('path', {
            d: 'M16.5 34 C16.5 29 22 27 32 27 C42.5 27 48 31 48 39.5 C48 49.5 42.5 57 32 57 C21.5 57 16.5 50.5 16.5 41 Z',
            fill: 'url(#mPalm)', stroke: 'rgba(30,36,56,0.34)', 'stroke-width': '0.85'
          }, svg);

          // Sculpted Thumb
          svgEl('path', {
            d: 'M18 37 C11 35 8.5 40.5 11.5 45.5 C14 49.5 19 52.5 23 53.5',
            fill: 'url(#mFinger)', stroke: 'rgba(30,36,56,0.34)', 'stroke-width': '0.85', 'stroke-linecap': 'round'
          }, svg);

          // Articulated Index Pointer Finger
          const fIdx = svgEl('g', { class: 'finger', id: 'f-idx' }, svg);
          svgEl('rect', { x: 16.5, y: 5, width: 9.2, height: 31, rx: 4.6, fill: 'url(#mFinger)', stroke: 'rgba(30,36,56,0.38)', 'stroke-width': '0.85' }, fIdx);
          svgEl('rect', { x: 18.6, y: 7.5, width: 2.5, height: 16, rx: 1.25, fill: 'url(#mSpec)' }, fIdx);
          svgEl('ellipse', { cx: 21.1, cy: 9.4, rx: 2.8, ry: 3.4, fill: '#FF9C78', 'fill-opacity': '0.42' }, fIdx);

          // Mira 4-point star emblem on back of hand
          svgEl('path', {
            d: 'M32 37.5 L33.4 41.6 L37.5 43 L33.4 44.4 L32 48.5 L30.6 44.4 L26.5 43 L30.6 41.6 Z',
            fill: 'url(#mCuff)'
          }, svg);

          return { svg, fIdx, fMid };
        }

        function ensure() {
          if (host && host.isConnected) return;
          host = document.createElement('div');
          host.setAttribute('data-mira-agent-ui', '1');
          host.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:none;user-select:none;overflow:hidden;';
          root = host.attachShadow({ mode: 'closed' });

          const style = document.createElement('style');
          style.textContent = `
            * { box-sizing: border-box; }
            .fx-layer { position: fixed; inset: 0; pointer-events: none; }
            .marker {
              position: fixed;
              border-radius: 10px;
              opacity: 0;
              pointer-events: none;
              border: 1.5px solid rgba(214, 56, 110, 0.78);
              background: linear-gradient(135deg, rgba(214, 56, 110, 0.11), rgba(122, 54, 209, 0.13));
              box-shadow: 0 0 0 1px rgba(255, 156, 120, 0.36), 0 0 22px rgba(214, 56, 110, 0.30);
              transition: left 240ms cubic-bezier(.2,.85,.25,1), top 240ms cubic-bezier(.2,.85,.25,1),
                          width 240ms cubic-bezier(.2,.85,.25,1), height 240ms cubic-bezier(.2,.85,.25,1),
                          opacity 320ms ease;
            }
            .rig {
              position: fixed;
              left: 0;
              top: 0;
              width: 0;
              height: 0;
              perspective: 540px;
              opacity: 0;
              will-change: transform, opacity;
              transition: opacity 260ms ease;
            }
            .rig.on { opacity: 1; }
            .ground-shadow {
              position: absolute;
              left: 4px;
              top: 40px;
              width: 40px;
              height: 16px;
              border-radius: 50%;
              background: radial-gradient(ellipse, rgba(12, 10, 28, 0.44) 0%, rgba(12, 10, 28, 0.15) 55%, rgba(12, 10, 28, 0) 76%);
              filter: blur(3.5px);
              transform: translate3d(0, 6px, 0) scale(1.08);
              transition: transform 140ms cubic-bezier(.2,.8,.2,1), opacity 140ms ease;
            }
            .rig.pressing .ground-shadow {
              transform: translate3d(-2px, -2px, 0) scale(0.76);
              opacity: 0.95;
            }
            .hand-3d {
              position: absolute;
              left: -17px;
              top: -6px;
              width: 66px;
              height: 74px;
              transform-style: preserve-3d;
              transform-origin: 18px 9px;
              will-change: transform;
              filter: drop-shadow(0 8px 14px rgba(18, 14, 38, 0.32));
              transition: filter 160ms ease;
            }
            .rig.idle .hand-3d {
              animation: miraFloat 2.4s ease-in-out infinite;
            }
            .rig.pressing .hand-3d {
              filter: drop-shadow(0 3px 6px rgba(18, 14, 38, 0.42));
            }
            @keyframes miraFloat {
              0%, 100% { transform: translate3d(0, 0, 0) rotateX(6deg) rotateY(-6deg); }
              50%      { transform: translate3d(0, -5px, 0) rotateX(11deg) rotateY(-2deg); }
            }
            .finger {
              transform-box: fill-box;
              transform-origin: 50% 88%;
              transition: transform 95ms cubic-bezier(.22, 1, .36, 1);
            }
            .finger.tap-down {
              transform: scaleY(0.82) translateY(3.5px) rotate(-3deg);
            }
            .badge {
              position: absolute;
              left: 38px;
              top: 32px;
              display: inline-flex;
              align-items: center;
              gap: 6px;
              padding: 5px 11px 5px 8px;
              border-radius: 999px;
              background: rgba(16, 17, 26, 0.88);
              border: 0.5px solid rgba(255, 255, 255, 0.24);
              backdrop-filter: blur(14px);
              -webkit-backdrop-filter: blur(14px);
              box-shadow: 0 6px 18px rgba(10, 10, 22, 0.34), inset 0 0.5px 0 rgba(255, 255, 255, 0.25);
              color: #F6F7FB;
              font: 600 11px/1 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
              letter-spacing: -0.01em;
              white-space: nowrap;
            }
            .orb {
              width: 9px;
              height: 9px;
              border-radius: 50%;
              background: conic-gradient(from 30deg, #D6386E, #FF9C78, #7A36D1, #D6386E);
              box-shadow: 0 0 8px rgba(214, 56, 110, 0.65);
              flex: none;
            }
            .rig.typing .orb, .rig.idle .orb {
              animation: orbSpin 1.4s linear infinite;
            }
            @keyframes orbSpin { to { transform: rotate(360deg); } }
            .ripple {
              position: fixed;
              border-radius: 50%;
              pointer-events: none;
              border: 2px solid #FF9C78;
              box-shadow: 0 0 14px rgba(214, 56, 110, 0.55);
              transform: translate(-50%, -50%) scale(0.15);
              opacity: 0.95;
              animation: miraRipple 540ms cubic-bezier(.16, 1, .3, 1) forwards;
            }
            .ripple.r2 {
              border-color: #7A36D1;
              border-width: 1.5px;
              animation-delay: 70ms;
              animation-duration: 620ms;
            }
            @keyframes miraRipple { to { transform: translate(-50%, -50%) scale(1.75); opacity: 0; } }
            .spark {
              position: fixed;
              width: 5px;
              height: 5px;
              border-radius: 50%;
              pointer-events: none;
              background: linear-gradient(135deg, #FF9C78, #D6386E);
              box-shadow: 0 0 8px rgba(255, 156, 120, 0.85);
              animation: miraSpark 460ms cubic-bezier(.16, 1, .3, 1) forwards;
            }
            @keyframes miraSpark {
              from { transform: translate(-50%, -50%) translate3d(0, 0, 0) scale(1); opacity: 1; }
              to   { transform: translate(-50%, -50%) translate3d(var(--dx), var(--dy), 0) scale(0.1); opacity: 0; }
            }
            .key-pop {
              position: fixed;
              padding: 2px 6px;
              border-radius: 6px;
              background: rgba(20, 20, 32, 0.9);
              border: 0.5px solid rgba(255, 255, 255, 0.24);
              color: #FFFFFF;
              font: 600 10px/1.2 ui-monospace, "SF Mono", Menlo, monospace;
              box-shadow: 0 4px 12px rgba(0, 0, 0, 0.28);
              pointer-events: none;
              animation: miraKeyPop 520ms cubic-bezier(.16, 1, .3, 1) forwards;
            }
            @keyframes miraKeyPop {
              0%   { transform: translate(-50%, 0) scale(0.75); opacity: 0; }
              22%  { transform: translate(-50%, -10px) scale(1.04); opacity: 1; }
              100% { transform: translate(-50%, -26px) scale(0.92); opacity: 0; }
            }
            .trail-dot {
              position: fixed;
              width: 7px;
              height: 7px;
              border-radius: 50%;
              pointer-events: none;
              background: radial-gradient(circle, rgba(255, 156, 120, 0.72), rgba(122, 54, 209, 0));
              transform: translate(-50%, -50%) scale(1);
              animation: miraTrail 380ms ease-out forwards;
            }
            @keyframes miraTrail { to { transform: translate(-50%, -50%) scale(0.1); opacity: 0; } }
            @media (prefers-reduced-motion: reduce) {
              .rig.idle .hand-3d, .rig.typing .orb, .rig.idle .orb { animation: none; }
            }
          `;
          root.appendChild(style);

          fxLayer = htmlEl('div', 'fx-layer', root);
          marker = htmlEl('div', 'marker', root);
          rig = htmlEl('div', 'rig', root);
          shadowEl = htmlEl('div', 'ground-shadow', rig);
          hand3d = htmlEl('div', 'hand-3d', rig);
          const built = buildHandSVG();
          hand3d.appendChild(built.svg);
          idxFinger = built.fIdx;
          midFinger = built.fMid;

          badge = htmlEl('div', 'badge', rig);
          htmlEl('span', 'orb', badge);
          badgeText = htmlEl('span', 'badge-text', badge);
          badgeText.textContent = 'Mira AI';

          (document.documentElement || document.body).appendChild(host);
          setPos(curX, curY);
        }

        function setPos(x, y, tiltX = 0, tiltY = 0, tiltZ = 0, scale = 1) {
          curX = x;
          curY = y;
          if (!rig) return;
          rig.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
          if (hand3d && !rig.classList.contains('idle')) {
            hand3d.style.transform = `rotateX(${tiltX.toFixed(1)}deg) rotateY(${tiltY.toFixed(1)}deg) rotateZ(${tiltZ.toFixed(1)}deg) scale(${scale.toFixed(3)})`;
          }
        }

        function show(label) {
          ensure();
          clearTimeout(fadeTimer);
          visible = true;
          if (label && badgeText) badgeText.textContent = label;
          rig.classList.add('on');
        }

        function setStatus(label, mode) {
          if (!visible || !rig) return;
          if (badgeText && label) badgeText.textContent = label;
          rig.classList.toggle('idle', mode === 'idle');
          rig.classList.toggle('typing', mode === 'typing');
          rig.classList.toggle('pressing', mode === 'pressing');
        }

        function highlight(el) {
          ensure();
          const r = el.getBoundingClientRect();
          Object.assign(marker.style, {
            left: (r.left - 4) + 'px',
            top: (r.top - 4) + 'px',
            width: (r.width + 8) + 'px',
            height: (r.height + 8) + 'px',
            opacity: '1'
          });
          clearTimeout(marker._t);
          marker._t = setTimeout(() => { if (marker) marker.style.opacity = '0'; }, 1500);
        }

        function spawnTrail(x, y) {
          if (!fxLayer || reducedMotion()) return;
          const dot = document.createElement('div');
          dot.className = 'trail-dot';
          dot.style.left = x + 'px';
          dot.style.top = y + 'px';
          fxLayer.appendChild(dot);
          setTimeout(() => dot.remove(), 400);
        }

        function spawnClickFX(x, y) {
          if (!fxLayer) return;
          for (const cls of ['ripple', 'ripple r2']) {
            const r = document.createElement('div');
            r.className = cls;
            r.style.cssText = `left:${x}px;top:${y}px;width:36px;height:36px;`;
            fxLayer.appendChild(r);
            setTimeout(() => r.remove(), 660);
          }
          if (reducedMotion()) return;
          for (let i = 0; i < 6; i++) {
            const ang = (i / 6) * Math.PI * 2 + 0.35;
            const dist = 16 + (i % 2) * 9;
            const s = document.createElement('div');
            s.className = 'spark';
            s.style.left = x + 'px';
            s.style.top = y + 'px';
            s.style.setProperty('--dx', (Math.cos(ang) * dist).toFixed(1) + 'px');
            s.style.setProperty('--dy', (Math.sin(ang) * dist).toFixed(1) + 'px');
            fxLayer.appendChild(s);
            setTimeout(() => s.remove(), 480);
          }
        }

        function spawnKeyPop(char) {
          if (!fxLayer || reducedMotion()) return;
          const k = document.createElement('div');
          k.className = 'key-pop';
          k.textContent = char === ' ' ? '␣' : char;
          k.style.left = (curX + 18 + (Math.random() * 14 - 7)) + 'px';
          k.style.top = (curY - 8) + 'px';
          fxLayer.appendChild(k);
          setTimeout(() => k.remove(), 540);
        }

        async function moveTo(tx, ty, label, token) {
          const myRun = token ?? runId;
          if (myRun !== runId) return false;
          show(label || 'Mira AI');
          if (!rig) return false;
          rig.classList.remove('idle', 'typing', 'pressing');
          const sx = curX, sy = curY;
          const dist = Math.hypot(tx - sx, ty - sy);
          if (document.hidden || reducedMotion() || dist < 6) {
            setPos(tx, ty, 6, -4, 0, 1);
            return myRun === runId;
          }
          const duration = Math.min(460, Math.max(210, dist * 0.45));
          // Natural gentle arc perpendicular to travel vector
          const mx = (sx + tx) / 2 + (ty - sy) * 0.12;
          const my = (sy + ty) / 2 - Math.min(46, Math.abs(tx - sx) * 0.14);
          const start = performance.now();
          let lastTrail = 0;

          await new Promise((resolve) => {
            let done = false;
            let rafHandle = 0;
            const finish = () => {
              if (done) return;
              done = true;
              cancelAnimationFrame(rafHandle);
              clearTimeout(deadline);
              if (myRun === runId && rig) setPos(tx, ty, 6, -4, 0, 1);
              resolve();
            };
            // Sekme arka plandayken WebKit rAF'ı durdurursa ajan asla sonsuza dek asılı kalmaz.
            const deadline = setTimeout(finish, duration + 260);
            function step(now) {
              if (done || myRun !== runId || !rig || document.hidden) { finish(); return; }
              const raw = Math.min(1, (now - start) / duration);
              // Smooth quintic ease-out
              const t = 1 - Math.pow(1 - raw, 4);
              const inv = 1 - t;
              const nx = inv * inv * sx + 2 * inv * t * mx + t * t * tx;
              const ny = inv * inv * sy + 2 * inv * t * my + t * t * ty;
              const vx = nx - curX;
              const vy = ny - curY;
              const bankY = Math.max(-18, Math.min(18, vx * 1.15));
              const bankX = Math.max(-14, Math.min(18, 6 - vy * 0.85));
              const bankZ = Math.max(-12, Math.min(12, vx * 0.55));
              setPos(nx, ny, bankX, bankY, bankZ, 1);
              if (now - lastTrail > 65 && raw > 0.1 && raw < 0.88) {
                lastTrail = now;
                spawnTrail(nx, ny);
              }
              if (raw < 1) rafHandle = requestAnimationFrame(step);
              else finish();
            }
            rafHandle = requestAnimationFrame(step);
          });
          return myRun === runId;
        }

        async function playClick(el, onImpact) {
          const myRun = runId;
          const r = el.getBoundingClientRect();
          const tx = Math.max(12, Math.min(innerWidth - 12, r.left + r.width / 2));
          const ty = Math.max(12, Math.min(innerHeight - 12, r.top + r.height / 2));
          if (!(await moveTo(tx, ty, 'Clicking…', myRun)) || !rig) return;
          highlight(el);
          // 3D press down
          rig.classList.add('pressing');
          if (idxFinger) idxFinger.classList.add('tap-down');
          setPos(tx, ty + 3, 24, -6, -4, 0.91);
          spawnClickFX(tx, ty);
          await wait(95);
          if (myRun !== runId) return;
          if (onImpact) onImpact();
          await wait(70);
          if (myRun !== runId || !rig) return;
          // Spring rebound
          rig.classList.remove('pressing');
          if (idxFinger) idxFinger.classList.remove('tap-down');
          setPos(tx, ty, 6, -4, 0, 1);
          setStatus('Mira AI', 'idle');
        }

        async function playType(el, value, submit, applyValue, onSubmit) {
          const myRun = runId;
          const r = el.getBoundingClientRect();
          const tx = Math.max(16, Math.min(innerWidth - 24, r.left + Math.min(r.width * 0.45, 110)));
          const ty = Math.max(16, Math.min(innerHeight - 24, r.top + r.height / 2));
          if (!(await moveTo(tx, ty, 'Typing…', myRun)) || !rig) return;
          highlight(el);

          // Focus tap
          rig.classList.add('pressing');
          if (idxFinger) idxFinger.classList.add('tap-down');
          setPos(tx, ty + 2, 20, -4, -2, 0.93);
          spawnClickFX(tx, ty);
          el.focus();
          await wait(85);
          if (myRun !== runId || !rig) return;
          rig.classList.remove('pressing');
          if (idxFinger) idxFinger.classList.remove('tap-down');

          // Shift slightly below-right of field so typed text stays crystal clear
          const restX = Math.min(innerWidth - 90, tx + 24);
          const restY = Math.min(innerHeight - 70, ty + 14);
          setPos(restX, restY, 12, -8, -4, 0.96);
          setStatus('Typing…', 'typing');

          const chars = [...String(value || '')];
          if (document.hidden || reducedMotion() || chars.length === 0) {
            applyValue(el, value);
          } else {
            // Stream smoothly in chunks capped to ~620ms so long queries never stall the agent
            const maxSteps = Math.min(chars.length, 22);
            const stepSize = Math.max(1, Math.ceil(chars.length / maxSteps));
            const delay = Math.min(48, Math.max(22, Math.round(520 / Math.max(1, Math.ceil(chars.length / stepSize)))));
            let built = '';
            let toggle = false;
            for (let i = 0; i < chars.length; i += stepSize) {
              if (myRun !== runId || !rig) return;
              const slice = chars.slice(i, i + stepSize).join('');
              built += slice;
              applyValue(el, built);
              toggle = !toggle;
              const f = toggle ? idxFinger : midFinger;
              if (f) f.classList.add('tap-down');
              setPos(restX + (toggle ? -2 : 2), restY + 2, 16, toggle ? -10 : -5, toggle ? -6 : -2, 0.95);
              if (i % (stepSize * 2) === 0 && slice.trim()) spawnKeyPop(slice[0]);
              await wait(Math.round(delay * 0.55));
              if (myRun !== runId || !rig) return;
              if (f) f.classList.remove('tap-down');
              setPos(restX, restY, 11, -8, -4, 0.97);
              await wait(Math.round(delay * 0.45));
            }
          }

          if (myRun !== runId) return;
          if (submit) {
            setStatus('Submitting ↵', 'pressing');
            if (idxFinger) idxFinger.classList.add('tap-down');
            spawnKeyPop('↵');
            await wait(95);
            if (myRun !== runId) return;
            if (idxFinger) idxFinger.classList.remove('tap-down');
            if (onSubmit) onSubmit();
          }
          setStatus('Mira AI', 'idle');
        }

        async function playScroll(direction) {
          const myRun = runId;
          const isDown = direction === 'scroll_down';
          const sx = Math.round(innerWidth * 0.62);
          const sy = Math.round(innerHeight * (isDown ? 0.62 : 0.38));
          if (!(await moveTo(sx, sy, isDown ? 'Scrolling down…' : 'Scrolling up…', myRun))) return 'cancelled';
          const before = scrollY;
          const delta = (isDown ? 1 : -1) * innerHeight * 0.8;
          const ey = sy + (isDown ? -48 : 48);
          if (rig) setPos(sx, ey, isDown ? 16 : -6, -4, isDown ? -5 : 5, 0.97);
          scrollBy({ top: delta, behavior: (document.hidden || reducedMotion()) ? 'instant' : 'smooth' });
          await wait((document.hidden || reducedMotion()) ? 40 : 340);
          if (myRun === runId && rig) {
            setPos(sx, sy, 6, -4, 0, 1);
            setStatus('Mira AI', 'idle');
          }
          return Math.abs(scrollY - before) < 5 ? 'could not scroll further' : 'scrolled';
        }

        function present(label) {
          show(label || 'Thinking…');
          setStatus(label || 'Thinking…', 'idle');
        }

        function clear() {
          runId += 1;
          if (marker) marker.style.opacity = '0';
          if (rig) {
            rig.classList.remove('on', 'idle', 'typing', 'pressing');
            setPos(curX, curY - 12, 0, 0, 0, 0.88);
          }
          visible = false;
          clearTimeout(fadeTimer);
          fadeTimer = setTimeout(() => {
            if (!visible && host) {
              host.remove();
              host = null; root = null; rig = null; hand3d = null; shadowEl = null;
              idxFinger = null; midFinger = null; badge = null; badgeText = null; marker = null; fxLayer = null;
            }
          }, 340);
        }

        return { moveTo, playClick, playType, playScroll, highlight, present, clear };
      })();

      function clear() { cursor.clear(); }
      function present(label) { cursor.present(label); }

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

      async function act(action, index, text, submit) {
        if (action === 'scroll_down' || action === 'scroll_up') {
          return await cursor.playScroll(action);
        }
        const el = elements[index - 1];
        if (!el || !el.isConnected) return 'error: element [' + index + '] does not exist on the current page';
        el.scrollIntoView({ block: 'center', behavior: 'instant' });
        if (action === 'click') {
          // Yeni sekmede açılacak bağlantılar aynı sekmede açılsın; ajan takibi kaybetmesin.
          const link = el.closest('a');
          if (link && link.target && link.target !== '_self') link.removeAttribute('target');
          await cursor.playClick(el, () => {
            const r = el.getBoundingClientRect();
            const opts = { bubbles: true, cancelable: true, view: window, clientX: r.left + r.width / 2, clientY: r.top + r.height / 2 };
            el.dispatchEvent(new PointerEvent('pointerdown', opts));
            el.dispatchEvent(new MouseEvent('mousedown', opts));
            if (el.focus) el.focus();
            el.dispatchEvent(new PointerEvent('pointerup', opts));
            el.dispatchEvent(new MouseEvent('mouseup', opts));
            el.click();
          });
          return 'clicked "' + labelOf(el) + '"';
        }
        if (action === 'type') {
          if (isSensitive(el)) return 'refused: this is a sensitive field (password or payment); the user must fill it';
          const fieldish = ['INPUT', 'TEXTAREA'].includes(el.tagName) || el.isContentEditable;
          const targetEl = fieldish ? el : el.querySelector('input,textarea,[contenteditable=true]');
          if (!targetEl) return 'error: [' + index + '] is not a text field';
          if (isSensitive(targetEl)) return 'refused: this is a sensitive field (password or payment); the user must fill it';
          await cursor.playType(targetEl, text, submit, setValue, () => pressEnter(targetEl));
          return 'typed "' + clean(text, 60) + '"' + (submit ? ' and pressed Enter' : '');
        }
        if (action === 'select') {
          if (el.tagName !== 'SELECT') {
            await cursor.playClick(el, () => el.click());
            return 'clicked (not a select box)';
          }
          const wanted = text.toLowerCase();
          const option = [...el.options].find(o => o.text.trim().toLowerCase() === wanted)
            || [...el.options].find(o => o.text.toLowerCase().includes(wanted) || o.value.toLowerCase() === wanted);
          if (!option) return 'error: no option "' + text + '"';
          await cursor.playClick(el, () => {
            el.value = option.value;
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          });
          return 'selected "' + clean(option.text, 40) + '"';
        }
        return 'error: unknown action';
      }

      window.__miraAgent = { v: 2, snapshot, readable, info, act, present, clear };
    }
    """#
}
