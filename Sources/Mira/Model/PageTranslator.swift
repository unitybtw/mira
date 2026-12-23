import NaturalLanguage
import SwiftUI
import Translation
import WebKit

/// Sayfa çevirisi: Apple'ın cihaz üzerinde çalışan çeviri motoru (Translation) kullanılır.
/// Metin hiçbir sunucuya gitmez; dil paketi ilk kullanımda macOS tarafından indirilir.
@MainActor
final class PageTranslator: ObservableObject {
    static let shared = PageTranslator()

    enum Phase: Equatable {
        case idle
        case translating(done: Int, total: Int)
        case translated
        case failed(String)
    }

    /// Sekme başına durum.
    @Published private(set) var phases: [UUID: Phase] = [:]
    /// Sekme başına algılanan sayfa dili.
    @Published private(set) var detected: [UUID: Locale.Language] = [:]
    /// SwiftUI'nin `.translationTask` değiştiricisine verilen ayar; değişince çeviri oturumu açılır.
    @Published private(set) var configuration: TranslationSession.Configuration?

    private var pending: [(tab: BrowserTab, nodes: [Node])] = []
    private var activeTab: BrowserTab?
    private static let world = WKContentWorld.world(name: "MiraTranslate")
    private let handler = MessageHandler()

    private struct Node: Decodable { let id: Int; let text: String }

    weak var store: BrowserStore?

    private init() { handler.translator = self }

    // MARK: - Ayarlar

    /// Çeviri hedefi: Ayarlar'da seçilen dil, yoksa sistem dili.
    var targetLanguage: Locale.Language {
        if let code = UserDefaults.standard.string(forKey: "mira.translate.target"), !code.isEmpty {
            return Locale.Language(identifier: code)
        }
        return Self.defaultTarget
    }

    /// Mac'in arayüzü İngilizce olup dil listesinde başka bir dil de varsa (ör. "en-TR, tr-TR")
    /// o dil hedef alınır: arayüzü İngilizce kullanan çoğu kişi sayfaları kendi diline çevirmek ister.
    static var defaultTarget: Locale.Language {
        Locale.Language(identifier: "en")
    }

    var offersTranslation: Bool {
        UserDefaults.standard.object(forKey: "mira.translate.offer") as? Bool ?? true
    }

    /// Kullanıcının "her zaman çevir" dediği diller.
    var alwaysTranslate: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: "mira.translate.always") ?? [])
    }

    func setAlwaysTranslate(_ code: String, _ value: Bool) {
        var set = alwaysTranslate
        if value { set.insert(code) } else { set.remove(code) }
        UserDefaults.standard.set(Array(set), forKey: "mira.translate.always")
        objectWillChange.send()
    }

    static func name(of language: Locale.Language) -> String {
        let code = language.languageCode?.identifier ?? language.minimalIdentifier
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    // MARK: - Durum

    func phase(of tab: BrowserTab) -> Phase { phases[tab.id] ?? .idle }

    /// Sayfa çevrilmiş ya da çevriliyor.
    func isActive(_ tab: BrowserTab) -> Bool {
        switch phase(of: tab) {
        case .translated, .translating: true
        case .idle, .failed: false
        }
    }

    /// Sayfa çeviriye uygun mu: öneri açık, dili algılandı ve hedef dilden farklı.
    func canTranslate(_ tab: BrowserTab) -> Bool {
        guard offersTranslation, let language = detected[tab.id] else { return false }
        return !Self.same(language, targetLanguage)
    }

    private var generations: [UUID: Int] = [:]

    private func bumpGeneration(for id: UUID) -> Int {
        let next = (generations[id] ?? 0) + 1
        generations[id] = next
        return next
    }

    private static func same(_ a: Locale.Language, _ b: Locale.Language) -> Bool {
        a.languageCode?.identifier == b.languageCode?.identifier
    }

    /// Sayfa yüklenince dili algılar; "her zaman çevir" listesindeyse kendiliğinden çevirir.
    func pageDidLoad(_ tab: BrowserTab) {
        let gen = bumpGeneration(for: tab.id)
        pending.removeAll { $0.tab === tab }
        phases[tab.id] = nil
        detected[tab.id] = nil
        guard let url = tab.webView.committedURL, url.scheme?.hasPrefix("http") == true else { return }
        let webView = tab.webView
        Task { @MainActor [weak self, weak tab] in
            guard let self, let tab else { return }
            let sample = try? await webView.callAsyncJavaScript(Self.sampleScript, contentWorld: Self.world) as? String
            guard self.generations[tab.id] == gen, tab.webView.committedURL == url, let sample, sample.count > 40 else { return }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(sample)
            guard let code = recognizer.dominantLanguage?.rawValue, code != "und" else { return }
            let language = Locale.Language(identifier: code)
            self.detected[tab.id] = language
            if !Self.same(language, self.targetLanguage), self.alwaysTranslate.contains(language.languageCode?.identifier ?? code) {
                self.translate(tab)
            }
        }
    }

    func forget(_ tab: BrowserTab) {
        generations[tab.id] = nil
        pending.removeAll { $0.tab === tab }
        phases[tab.id] = nil
        detected[tab.id] = nil
    }

    // MARK: - Çeviri

    func translate(_ tab: BrowserTab) {
        switch phase(of: tab) {
        case .translating, .translated: return
        case .idle, .failed: break
        }
        let gen = bumpGeneration(for: tab.id)
        let controller = tab.webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: "miraTranslate", contentWorld: Self.world)
        controller.add(handler, contentWorld: Self.world, name: "miraTranslate")
        withAnimation(BrowserStore.snappy) { phases[tab.id] = .translating(done: 0, total: 0) }
        Task { @MainActor [weak self, weak tab] in
            guard let self, let tab else { return }
            do {
                _ = try await tab.webView.callAsyncJavaScript(Self.engineScript, contentWorld: Self.world)
                let json = try await tab.webView.callAsyncJavaScript("return window.__miraTranslate.collect(document.body)", contentWorld: Self.world) as? String ?? "[]"
                guard self.generations[tab.id] == gen, self.phase(of: tab) != .idle else { return }
                let nodes = try JSONDecoder().decode([Node].self, from: Data(json.utf8))
                guard !nodes.isEmpty else {
                    self.phases[tab.id] = .failed("No text to translate")
                    return
                }
                self.enqueue(tab, nodes)
            } catch {
                if self.generations[tab.id] == gen, self.phase(of: tab) != .idle {
                    self.phases[tab.id] = .failed("Couldn't read the page")
                }
            }
        }
    }

    /// Çeviriyi kaldırıp sayfanın özgün metnine döner.
    func showOriginal(_ tab: BrowserTab) {
        _ = bumpGeneration(for: tab.id)
        pending.removeAll { $0.tab === tab }
        tab.webView.evaluateJavaScript("window.__miraTranslate && window.__miraTranslate.restore()", in: nil, in: Self.world, completionHandler: nil)
        withAnimation(BrowserStore.snappy) { phases[tab.id] = .idle }
    }

    /// Sayfaya sonradan eklenen metinler (sonsuz kaydırma, yorumlar…) de çevrilir.
    fileprivate func received(_ body: Any, from webView: WKWebView?) {
        guard let webView, let tab = store?.tabs.first(where: { $0.webView === webView }),
              phase(of: tab) == .translated,
              let json = body as? String,
              let nodes = try? JSONDecoder().decode([Node].self, from: Data(json.utf8)), !nodes.isEmpty else { return }
        enqueue(tab, nodes)
    }

    private func enqueue(_ tab: BrowserTab, _ nodes: [Node]) {
        pending.append((tab, nodes))
        if activeTab == nil { startNext() }
    }

    /// Sıradaki iş için çeviri oturumu açılır; SwiftUI gerekirse dil paketi indirme penceresini gösterir.
    private func startNext() {
        guard let job = pending.first else { activeTab = nil; return }
        activeTab = job.tab
        let source = detected[job.tab.id]
        if var configuration, configuration.source == source, configuration.target == targetLanguage {
            configuration.invalidate()
            self.configuration = configuration
        } else {
            configuration = TranslationSession.Configuration(source: source, target: targetLanguage)
        }
    }

    /// `.translationTask` oturum hazır olunca bunu çağırır.
    func run(_ session: TranslationSession) async {
        while let job = pending.first, job.tab === activeTab {
            pending.removeFirst()
            await translate(job.nodes, in: job.tab, with: session)
        }
        activeTab = nil
        if !pending.isEmpty { startNext() }
    }

    private func translate(_ nodes: [Node], in tab: BrowserTab, with session: TranslationSession) async {
        let gen = generations[tab.id] ?? 0
        let isFirstPass = phase(of: tab) != .translated
        var done = 0
        // Ekranda görünen üst kısım önce çevrilir; büyük sayfalarda bölümler halinde ilerler.
        for chunk in stride(from: 0, to: nodes.count, by: 60).map({ Array(nodes[$0..<min($0 + 60, nodes.count)]) }) {
            guard !Task.isCancelled, generations[tab.id] == gen, phase(of: tab) != .idle else { return }
            let requests = chunk.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: String($0.id)) }
            do {
                let responses = try await session.translations(from: requests)
                guard !Task.isCancelled, generations[tab.id] == gen, phase(of: tab) != .idle else { return }
                var map: [String: String] = [:]
                for response in responses { if let id = response.clientIdentifier { map[id] = response.targetText } }
                let data = try JSONSerialization.data(withJSONObject: map)
                _ = try? await tab.webView.callAsyncJavaScript(
                    "window.__miraTranslate && window.__miraTranslate.apply(JSON.parse(map))",
                    arguments: ["map": String(decoding: data, as: UTF8.self)], contentWorld: Self.world
                )
                done += chunk.count
                if isFirstPass, generations[tab.id] == gen, phase(of: tab) != .idle {
                    phases[tab.id] = .translating(done: done, total: nodes.count)
                }
            } catch {
                if isFirstPass, generations[tab.id] == gen, phase(of: tab) != .idle {
                    withAnimation(BrowserStore.snappy) { phases[tab.id] = .failed(Self.message(for: error)) }
                    tab.webView.evaluateJavaScript("window.__miraTranslate && window.__miraTranslate.restore()", in: nil, in: Self.world, completionHandler: nil)
                }
                return
            }
        }
        if isFirstPass, generations[tab.id] == gen, phase(of: tab) != .idle {
            withAnimation(BrowserStore.snappy) { phases[tab.id] = .translated }
            tab.webView.evaluateJavaScript("window.__miraTranslate && window.__miraTranslate.observe()", in: nil, in: Self.world, completionHandler: nil)
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? TranslationError {
            switch error {
            case .unsupportedSourceLanguage, .unsupportedLanguagePairing: return "This language pair isn't supported"
            case .unableToIdentifyLanguage: return "Couldn't detect the page language"
            default: break
            }
        }
        if (error as NSError).domain == NSCocoaErrorDomain, (error as NSError).code == NSUserCancelledError {
            return "Language pack not downloaded"
        }
        return "Translation failed"
    }

    // MARK: - Betikler

    /// Dil algılamak için sayfadan kısa bir metin örneği.
    private static let sampleScript = """
    const main = document.querySelector('main, article, [role=main]') || document.body;
    if (!main) return '';
    return (document.title + ' ' + main.innerText).replace(/\\s+/g, ' ').slice(0, 1500);
    """

    /// Metin düğümlerini toplar, çeviriyi yerleştirir, özgün metni geri koyar.
    private static let engineScript = """
    if (window.__miraTranslate) return;
    const SKIP = new Set(['SCRIPT','STYLE','NOSCRIPT','CODE','PRE','KBD','SAMP','TEXTAREA','SVG','MATH','CANVAS','IFRAME','TEMPLATE']);
    const originals = new Map();   // id -> { node, text }
    const ids = new WeakMap();
    let nextId = 1, observer = null, queued = [], timer = null;

    const skipped = el => {
      for (let e = el; e && e !== document.documentElement; e = e.parentElement) {
        if (SKIP.has(e.tagName) || e.isContentEditable || e.getAttribute('translate') === 'no' || e.classList.contains('notranslate')) return true;
      }
      return false;
    };
    const visibleOrder = (a, b) => (a.top - b.top);
    // Biçim etiketleri (kalın, italik…): bunlarla bölünmüş cümleler tek parça çevrilir.
    const INLINE = new Set(['B','STRONG','I','EM','SPAN','SMALL','MARK','U','S','SUB','SUP','ABBR','CITE','Q','TIME','FONT','BR','WBR']);
    const displayCache = new WeakMap();
    const isInline = el => {
      if (!displayCache.has(el)) displayCache.set(el, getComputedStyle(el).display.startsWith('inline'));
      return displayCache.get(el);
    };
    const blockOf = el => { while (el && el !== document.body && isInline(el)) el = el.parentElement; return el; };
    const grouped = new WeakSet();
    const textNodesIn = root => {
      const list = [], w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      for (let n = w.nextNode(); n; n = w.nextNode()) if (n.nodeValue.trim()) list.push(n);
      return list;
    };
    // Blok yalnızca düz metin ve biçim etiketlerinden oluşuyorsa cümle bütün olarak çevrilebilir.
    const groupable = block => block && block !== document.body && !grouped.has(block)
      && [...block.querySelectorAll('*')].every(e => INLINE.has(e.tagName))
      && textNodesIn(block).length > 1 && block.textContent.length < 4000;

    function collectFrom(root) {
      const out = [];
      if (!root) return out;
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
        acceptNode(n) {
          const t = n.nodeValue;
          if (!t || t.trim().length < 2 || !/\\p{L}/u.test(t) || ids.has(n)) return NodeFilter.FILTER_REJECT;
          return skipped(n.parentElement) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
        }
      });
      const found = [];
      for (let n = walker.nextNode(); n; n = walker.nextNode()) found.push(n);
      for (const n of found) {
        if (ids.has(n)) continue;
        const id = nextId++;
        const block = blockOf(n.parentElement);
        let text;
        if (groupable(block)) {
          grouped.add(block);
          const nodes = textNodesIn(block);
          nodes.forEach(t => ids.set(t, id));
          originals.set(id, { nodes, texts: nodes.map(t => t.nodeValue) });
          text = block.textContent.replace(/\\s+/g, ' ').trim();
        } else {
          ids.set(n, id);
          originals.set(id, { node: n, text: n.nodeValue });
          text = n.nodeValue.trim();
        }
        const rect = n.parentElement.getBoundingClientRect();
        out.push({ id, text, top: rect.top < 0 ? 1e6 + rect.top : rect.top });
      }
      // Görünen kısım önce çevrilsin.
      out.sort(visibleOrder);
      return out.map(({ id, text }) => ({ id, text }));
    }

    window.__miraTranslate = {
      collect(root) {
        const nodes = collectFrom(root);
        for (const el of document.querySelectorAll('input[placeholder], textarea[placeholder]')) {
          if (skipped(el.parentElement)) continue;
          const id = nextId++;
          originals.set(id, { el, attr: 'placeholder', text: el.placeholder });
          nodes.push({ id, text: el.placeholder });
        }
        return JSON.stringify(nodes);
      },
      apply(map) {
        if (observer) observer.disconnect();
        for (const [id, translated] of Object.entries(map)) {
          const entry = originals.get(Number(id));
          if (!entry || !translated) continue;
          if (entry.attr) { entry.el.setAttribute(entry.attr, translated); continue; }
          if (entry.nodes) {
            // Cümlenin tamamı ilk metin parçasına yazılır, diğerleri boşaltılır.
            entry.nodes.forEach((t, i) => { t.nodeValue = i === 0 ? translated + ' ' : ''; });
            continue;
          }
          const lead = entry.text.match(/^\\s*/)[0], trail = entry.text.match(/\\s*$/)[0];
          entry.node.nodeValue = lead + translated + trail;
          entry.translated = entry.node.nodeValue;
        }
        if (observer) this.observe();
        document.documentElement.setAttribute('data-mira-translated', '');
      },
      restore() {
        if (observer) { observer.disconnect(); observer = null; }
        for (const entry of originals.values()) {
          if (entry.attr) entry.el.setAttribute(entry.attr, entry.text);
          else if (entry.nodes) entry.nodes.forEach((t, i) => { t.nodeValue = entry.texts[i]; });
          else if (entry.node.isConnected) entry.node.nodeValue = entry.text;
        }
        originals.clear();
        document.documentElement.removeAttribute('data-mira-translated');
        delete window.__miraTranslate;
      },
      observe() {
        if (!observer) {
          observer = new MutationObserver(list => {
            for (const m of list) for (const n of m.addedNodes) {
              if (n.nodeType === 1 || n.nodeType === 3) queued.push(n.nodeType === 3 ? n.parentElement : n);
            }
            clearTimeout(timer);
            timer = setTimeout(() => {
              const roots = queued.filter(Boolean); queued = [];
              const nodes = roots.flatMap(r => r.isConnected ? collectFrom(r) : []);
              if (nodes.length) webkit.messageHandlers.miraTranslate.postMessage(JSON.stringify(nodes));
            }, 500);
          });
        }
        observer.observe(document.body, { childList: true, subtree: true });
      },
    };
    """
}

private final class MessageHandler: NSObject, WKScriptMessageHandler {
    weak var translator: PageTranslator?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            translator?.received(message.body, from: message.webView)
        }
    }
}

/// Ana pencereye eklenir: çeviri oturumu SwiftUI üzerinden açılır, gerekirse dil paketi indirme penceresi görünür.
struct TranslationHost: ViewModifier {
    @ObservedObject private var translator = PageTranslator.shared

    func body(content: Content) -> some View {
        content.translationTask(translator.configuration) { session in
            await translator.run(session)
        }
    }
}
