import WebKit

/// Okuma modunda gösterilen, sayfadan ayıklanmış makale.
struct ReaderContent: Equatable {
    let title: String
    let byline: String
    let site: String
    let html: String
    let minutes: Int
    let url: URL
}

/// Safari'deki Okuyucu gibi: makaleyi reklamsız, sade bir sayfada gösterir.
@MainActor
enum ReaderMode {
    static let world = WKContentWorld.world(name: "MiraReader")

    /// Sayfa bir makaleye benziyorsa adres çubuğunda okuma modu düğmesi görünür.
    static func checkAvailability(of tab: BrowserTab) {
        guard let url = tab.webView.committedURL, ["http", "https"].contains(url.scheme ?? ""), url.path().count > 1 else {
            tab.isReaderAvailable = false
            return
        }
        let js = """
        return [...document.querySelectorAll('article p, main p, p')]
          .filter(p => (p.innerText || '').trim().length > 110).length;
        """
        Task { @MainActor [weak tab] in
            guard let tab else { return }
            let count = (try? await tab.webView.callAsyncJavaScript(js, contentWorld: world)) as? Int ?? 0
            guard tab.webView.committedURL == url else { return }
            tab.isReaderAvailable = count >= 4
        }
    }

    static func extract(from tab: BrowserTab) async -> ReaderContent? {
        guard let url = tab.webView.committedURL,
              let raw = try? await tab.webView.callAsyncJavaScript(extractor, contentWorld: world) as? String,
              let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let html = json["html"] as? String, !html.isEmpty else { return nil }
        let words = json["words"] as? Int ?? 0
        return ReaderContent(
            title: json["title"] as? String ?? tab.title,
            byline: json["byline"] as? String ?? "",
            site: json["site"] as? String ?? (url.host() ?? ""),
            html: html,
            minutes: max(1, Int((Double(words) / 200).rounded())),
            url: url
        )
    }

    // MARK: Sayfa şablonu

    static func document(for content: ReaderContent, theme: String, fontSize: Int, serif: Bool) -> String {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let meta = [content.site, content.byline, "\(content.minutes) min read"].filter { !$0.isEmpty }.map(escape).joined(separator: " · ")
        return """
        <!DOCTYPE html>
        <html data-theme="\(theme)" data-font="\(serif ? "serif" : "sans")" style="--size:\(fontSize)px">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src * data:; media-src *; style-src 'unsafe-inline'; frame-src https://www.youtube.com https://www.youtube-nocookie.com https://player.vimeo.com;">
        <style>\(css)</style>
        </head>
        <body>
        <article>
          <header>
            <p class="meta">\(meta)</p>
            <h1>\(escape(content.title))</h1>
          </header>
          <div class="content">\(content.html)</div>
        </article>
        </body>
        </html>
        """
    }

    /// Okuma ayarları sayfa yeniden yüklenmeden değişir.
    static func settingsScript(theme: String, fontSize: Int, serif: Bool) -> String {
        """
        document.documentElement.dataset.theme = '\(theme)';
        document.documentElement.dataset.font = '\(serif ? "serif" : "sans")';
        document.documentElement.style.setProperty('--size', '\(fontSize)px');
        """
    }

    private static let css = """
    :root { color-scheme: light dark; }
    html[data-theme=light] { --bg: #ffffff; --fg: #1d1d1f; --muted: #6e6e73; --link: #0066cc; --rule: rgba(0,0,0,.1); --code: #f2f2f4; }
    html[data-theme=sepia] { --bg: #f8f1e3; --fg: #4b3a26; --muted: #8b7356; --link: #a0522d; --rule: rgba(75,58,38,.15); --code: #efe5d1; }
    html[data-theme=dark]  { --bg: #1b1b1d; --fg: #e3e3e6; --muted: #98989f; --link: #5eaaff; --rule: rgba(255,255,255,.12); --code: #2a2a2e; }
    html[data-theme=gray]  { --bg: #4a4a4e; --fg: #ececef; --muted: #c4c4ca; --link: #8cc4ff; --rule: rgba(255,255,255,.15); --code: #58585d; }
    html { background: var(--bg); color: var(--fg); transition: background .35s ease, color .35s ease; }
    html[data-font=serif] body { font-family: "New York", ui-serif, "Iowan Old Style", Georgia, serif; }
    html[data-font=sans] body { font-family: -apple-system, "SF Pro Text", system-ui, sans-serif; }
    body { margin: 0; padding: 92px 28px 120px; font-size: var(--size); line-height: 1.68; -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility; }
    article { max-width: 680px; margin: 0 auto; animation: rise .5s cubic-bezier(.2,.8,.2,1) both; }
    @keyframes rise { from { opacity: 0; transform: translateY(14px); } to { opacity: 1; transform: none; } }
    header { margin-bottom: 2.2em; padding-bottom: 1.4em; border-bottom: 1px solid var(--rule); }
    .meta { font: 600 13px -apple-system, system-ui; letter-spacing: .02em; text-transform: uppercase; color: var(--muted); margin: 0 0 .9em; }
    h1 { font-size: 2.05em; line-height: 1.18; margin: 0; letter-spacing: -0.015em; font-weight: 700; }
    h2 { font-size: 1.4em; line-height: 1.3; margin: 1.8em 0 .6em; }
    h3, h4 { font-size: 1.15em; margin: 1.6em 0 .5em; }
    p { margin: 0 0 1.15em; }
    a { color: var(--link); text-decoration: none; border-bottom: 1px solid color-mix(in srgb, var(--link) 35%, transparent); }
    img, video { max-width: 100%; height: auto; border-radius: 10px; display: block; margin: 1.6em auto; }
    figure { margin: 1.8em 0; }
    figcaption { font: 13px/1.5 -apple-system, system-ui; color: var(--muted); text-align: center; margin-top: -.8em; }
    blockquote { margin: 1.5em 0; padding: .2em 0 .2em 1.1em; border-left: 3px solid var(--link); color: var(--muted); font-style: italic; }
    pre, code { font: .86em/1.55 ui-monospace, "SF Mono", Menlo, monospace; background: var(--code); border-radius: 6px; }
    code { padding: .12em .35em; }
    pre { padding: 1em 1.2em; overflow-x: auto; }
    pre code { padding: 0; background: none; }
    ul, ol { padding-left: 1.4em; margin: 0 0 1.2em; }
    li { margin: .35em 0; }
    hr { border: 0; border-top: 1px solid var(--rule); margin: 2.4em 0; }
    table { border-collapse: collapse; width: 100%; font-size: .9em; margin: 1.5em 0; display: block; overflow-x: auto; }
    th, td { border-bottom: 1px solid var(--rule); padding: .5em .7em; text-align: left; }
    iframe { width: 100%; aspect-ratio: 16 / 9; border: 0; border-radius: 10px; margin: 1.6em 0; }
    ::selection { background: color-mix(in srgb, var(--link) 30%, transparent); }
    """

    // MARK: Makaleyi ayıklama

    private static let extractor = #"""
    const BAD = /(reference|reflist|citation|\bcite|navbox|infobox|hatnote|editsection|mw-jump|catlinks|toc\b|printfooter|comment|meta|footer|footnote|sidebar|share|social|related|promo|advert|\bads?\b|sponsor|newsletter|subscribe|cookie|banner|popup|modal|\bnav\b|navbar|menu|breadcrumb|toolbar|widget|recommend|outbrain|taboola|signup|paywall)/i;
    const GOOD = /(article|content|post|story|entry|main|body|text|caption|figure)/i;
    const len = (el) => ((el && el.innerText) || '').trim().length;
    const linkDensity = (el) => {
      const total = len(el) || 1;
      let links = 0;
      el.querySelectorAll('a').forEach(a => { links += len(a); });
      return links / total;
    };
    const idOf = (el) => (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '');

    const scores = new Map();
    const inBad = (el) => {
      for (let node = el; node && node !== document.body; node = node.parentElement) {
        const id = idOf(node);
        if (BAD.test(id) && !GOOD.test(id)) return true;
      }
      return false;
    };
    document.querySelectorAll('p, pre, blockquote, li').forEach(p => {
      const n = len(p);
      if (n < 50 || inBad(p)) return;
      // Liste öğeleri (kaynakça, menü) paragraflardan çok daha az sayılır.
      const weight = p.tagName === 'LI' ? 0.25 : 1;
      const score = weight * (1 + Math.min(n / 100, 3) + Math.min(((p.innerText || '').split(',').length - 1) * 0.5, 3));
      const parent = p.parentElement, grand = parent && parent.parentElement;
      if (parent) scores.set(parent, (scores.get(parent) || 0) + score);
      if (grand) scores.set(grand, (scores.get(grand) || 0) + score / 2);
    });
    let best = null, bestScore = 0;
    for (const [el, raw] of scores) {
      let s = raw * (1 - linkDensity(el));
      const id = idOf(el);
      if (BAD.test(id) && !GOOD.test(id)) s *= 0.25;
      if (GOOD.test(id)) s *= 1.25;
      if (s > bestScore) { bestScore = s; best = el; }
    }
    // Paragraflar birkaç kardeş kutuya dağılmışsa, aynı üst öğedeki içerik birlikte alınır.
    if (best && best.parentElement && best.parentElement !== document.body) {
      const parent = best.parentElement;
      const siblings = [...parent.children].filter(c => c !== best && (scores.get(c) || 0) > bestScore * 0.3);
      if (siblings.length && linkDensity(parent) < 0.35) best = parent;
    }
    const article = document.querySelector('article');
    if (article && len(article) > 600 && (!best || !article.contains(best)) && len(article) > len(best) * 0.8) best = article;
    if (!best || len(best) < 350) return null;

    const clone = best.cloneNode(true);
    clone.querySelectorAll('script, style, noscript, link, meta, base, object, embed, applet, template, form, button, input, select, textarea, nav, aside, footer, svg, canvas, [aria-hidden="true"], [hidden], [role="navigation"], [role="complementary"], dialog').forEach(n => n.remove());
    clone.querySelectorAll('iframe').forEach(f => {
      try {
        const u = new URL(f.getAttribute('src') || '', location.href);
        const h = u.hostname.toLowerCase();
        const ok = u.protocol === 'https:' && (
          ((h === 'www.youtube.com' || h === 'youtube.com' || h === 'www.youtube-nocookie.com' || h === 'youtube-nocookie.com') && u.pathname.startsWith('/embed/'))
          || h === 'player.vimeo.com'
        );
        if (!ok) f.remove();
      } catch (e) { f.remove(); }
    });
    // Kaynakça, bilgi kutusu, gezinme kutusu gibi bölümler boyutuna bakılmadan atılır.
    const STRONG = /(reference|reflist|references|navbox|infobox|hatnote|editsection|catlinks|\btoc\b|printfooter|sidebar|related|share|social|newsletter|comments?\b|advert|sponsor|promo)/i;
    clone.querySelectorAll('sup.reference, .mw-editsection, .noprint, .mw-empty-elt, [role="note"]').forEach(n => n.remove());
    [...clone.querySelectorAll('*')].forEach(n => {
      if (!clone.contains(n)) return;
      const id = idOf(n);
      if (STRONG.test(id) && !/(article|content|post-body|entry-content)/i.test(id)) { n.remove(); return; }
      if (BAD.test(id) && !GOOD.test(id) && len(n) < 800) n.remove();
    });
    // "Kaynakça", "Dış bağlantılar" gibi sondaki başlıklardan sonrası atılır.
    const tail = /^(kaynakça|kaynaklar|notlar|dış bağlantılar|ayrıca bakınız|references|notes|external links|see also|further reading|bibliography)$/i;
    for (const h of [...clone.querySelectorAll('h2, h3')]) {
      if (!clone.contains(h) || !tail.test((h.textContent || '').trim())) continue;
      const block = h.closest('.mw-heading') || h;
      let node = block;
      while (node && node.parentElement && node.parentElement !== clone && !node.nextElementSibling) node = node.parentElement;
      let next = node.nextElementSibling;
      while (next) { const after = next.nextElementSibling; next.remove(); next = after; }
      block.remove();
      break;
    }

    const absolute = (value) => { try { return new URL(value, location.href).href; } catch (e) { return ''; } };
    const KEEP = new Set(['href', 'src', 'alt', 'title', 'colspan', 'rowspan', 'start']);
    clone.querySelectorAll('*').forEach(n => {
      if (n.tagName === 'IMG') {
        const lazy = n.getAttribute('data-src') || n.getAttribute('data-lazy-src') || n.getAttribute('data-original') || n.getAttribute('data-url');
        const srcset = (n.getAttribute('srcset') || n.getAttribute('data-srcset') || '').split(',').map(s => s.trim().split(' ')[0]).filter(Boolean);
        let src = n.getAttribute('src') || '';
        if (lazy) src = lazy;
        if ((!src || src.startsWith('data:')) && srcset.length) src = srcset[srcset.length - 1];
        if (!src || src.startsWith('data:image/gif')) { n.remove(); return; }
        n.setAttribute('src', absolute(src));
        n.setAttribute('loading', 'lazy');
      }
      if (n.tagName === 'PICTURE') n.querySelectorAll('source').forEach(s => s.remove());
      if (n.tagName === 'A') {
        const href = (n.getAttribute('href') || '').trim();
        try {
          const parsed = new URL(href, location.href);
          if (parsed.protocol === 'http:' || parsed.protocol === 'https:' || parsed.protocol === 'mailto:') {
            n.setAttribute('href', parsed.href);
          } else {
            n.removeAttribute('href');
          }
        } catch (e) { n.removeAttribute('href'); }
      }
      if (n.tagName === 'IFRAME') n.setAttribute('src', absolute(n.getAttribute('src')));
      for (const attr of [...n.attributes]) if (!KEEP.has(attr.name) && !(n.tagName === 'IMG' && attr.name === 'loading')) n.removeAttribute(attr.name);
    });
    // Boş kalan kutular temizlenir.
    clone.querySelectorAll('div, span, section, p').forEach(n => {
      if (!n.textContent.trim() && !n.querySelector('img, video, iframe, picture')) n.remove();
    });

    const meta = (sel) => { const m = document.querySelector(sel); return m ? (m.getAttribute('content') || m.textContent || '').trim() : ''; };
    let title = meta('meta[property="og:title"]') || (document.querySelector('h1') || {}).innerText || document.title;
    title = (title || '').trim();
    // "Ay - Vikipedi" gibi başlıklardaki site adı atılır.
    const siteName = meta('meta[property="og:site_name"]');
    for (const sep of [' - ', ' | ', ' — ', ' – ', ' · ']) {
      const i = title.lastIndexOf(sep);
      if (i > 0 && (!siteName || title.slice(i + sep.length).trim().toLowerCase() === siteName.toLowerCase() || title.length - i < 28)) { title = title.slice(0, i).trim(); break; }
    }
    const firstH1 = clone.querySelector('h1');
    if (firstH1 && title && firstH1.innerText.trim().slice(0, 40) === title.slice(0, 40)) firstH1.remove();
    let byline = meta('meta[name="author"]') || meta('[rel="author"]') || meta('.byline') || meta('.author');
    if (byline.length > 60) byline = '';
    const site = meta('meta[property="og:site_name"]') || location.hostname.replace(/^www\./, '');
    if (!clone.querySelector('img')) {
      const lead = meta('meta[property="og:image"]');
      if (lead) clone.insertAdjacentHTML('afterbegin', '<img src="' + absolute(lead).replace(/"/g, '&quot;') + '" alt="">');
    }
    const words = (clone.textContent || '').trim().split(/\s+/).length;
    return JSON.stringify({ title, byline, site, html: clone.innerHTML, words });
    """#
}
