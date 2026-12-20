import WebKit

/// Bir sekmedeki medyanın (video/ses) özeti.
struct MediaState: Equatable {
    /// Medya oynuyor (sessiz olsa bile).
    var isPlaying: Bool
    /// Ses duyuluyor.
    var isAudible: Bool
    /// Sesli bir video oynuyor (PiP'e alınabilir).
    var hasAudibleVideo: Bool
    var isPictureInPicture: Bool
    var title: String?
    var artist: String?
    var artworkURL: URL?
}

/// Bir çerçevenin (sayfa ya da iframe) bildirdiği medya durumu.
struct FrameMedia {
    let frame: WKFrameInfo
    var isPlaying: Bool
    var isAudible: Bool
    var hasMedia: Bool
    var hasAudibleVideo: Bool
    var isPictureInPicture: Bool
    var title: String?
    var artist: String?
    var artworkURL: URL?
}

/// Sayfalara ayrı bir JavaScript dünyasında küçük bir betik ekler; betik video ve ses
/// öğelerinin olaylarını dinleyip durumu bildirir, oynat/duraklat ve sessize alma komutlarını uygular.
/// Sayfanın kendi betikleri bu dünyayı göremez.
@MainActor
final class MediaCenter: NSObject, WKScriptMessageHandler {
    static let shared = MediaCenter()
    static let world = WKContentWorld.world(name: "MiraMedia")
    private static let handlerName = "miraMedia"

    weak var store: BrowserStore?
    /// Aynı içerik denetleyicisine (açılır pencereler paylaşabilir) betik iki kez eklenmesin.
    private let configured = NSHashTable<WKUserContentController>.weakObjects()

    func install(on controller: WKUserContentController) {
        guard !configured.contains(controller) else { return }
        configured.add(controller)
        controller.addUserScript(WKUserScript(
            source: Self.script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Self.world
        ))
        controller.add(self, contentWorld: Self.world, name: Self.handlerName)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let id = body["id"] as? String,
              let webView = message.webView, let tab = store?.tab(for: webView) else { return }
        // PiP penceresindeki "sekmeye dön" düğmesi: Arc'taki gibi o sekmeye geçilir.
        if body["action"] as? String == "restore" {
            store?.returnFromPictureInPicture(to: tab)
            return
        }
        let media = FrameMedia(
            frame: message.frameInfo,
            isPlaying: body["playing"] as? Bool ?? false,
            isAudible: body["audible"] as? Bool ?? false,
            hasMedia: body["has"] as? Bool ?? false,
            hasAudibleVideo: body["video"] as? Bool ?? false,
            isPictureInPicture: body["pip"] as? Bool ?? false,
            title: (body["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            artist: (body["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            // Kapak görseli sayfadan gelir: yalnızca web adresleri kabul edilir (file:// ile yerel dosya okunmasın).
            artworkURL: (body["artwork"] as? String).flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        )
        tab.updateMedia(frameID: id, media)
    }

    static func run(_ command: String, in frame: WKFrameInfo?, of webView: WKWebView) {
        webView.evaluateJavaScript(
            "window.__miraMedia && window.__miraMedia.\(command)", in: frame, in: world, completionHandler: nil
        )
    }

    private static let script = """
    (() => {
      if (window.__miraMedia) return;
      const id = Math.random().toString(36).slice(2) + Date.now().toString(36);
      let muted = false;
      let autoPiP = false;
      // Mira'nın kendisi PiP'ten çıkardığı an; bu çıkış "sekmeye dön" sayılmaz.
      let exitingAt = 0;
      const media = () => Array.from(document.querySelectorAll('video, audio'));
      const send = () => {
        const els = media();
        const running = els.filter(e => !e.paused && !e.ended);
        const playing = running.length > 0;
        const audible = running.some(e => !e.muted && e.volume > 0);
        const video = running.some(e => e.tagName === 'VIDEO' && !e.muted && e.volume > 0 && e.videoWidth > 0);
        const pip = !!document.pictureInPictureElement
          || els.some(e => { try { return e.webkitPresentationMode === 'picture-in-picture'; } catch (x) { return false; } });
        const has = els.some(e => (playing && !e.paused) || (e.currentTime > 0 && !e.ended && (e.duration || 0) > 0));
        let title = null, artist = null, artwork = null;
        try {
          const m = navigator.mediaSession && navigator.mediaSession.metadata;
          if (m) {
            title = m.title || null;
            artist = m.artist || null;
            if (m.artwork && m.artwork.length) artwork = m.artwork[m.artwork.length - 1].src;
          }
        } catch (e) {}
        try {
          window.webkit.messageHandlers.miraMedia.postMessage({ id, playing, audible, has, video, pip, title, artist, artwork });
        } catch (e) {}
      };
      let timer = null;
      const schedule = () => { clearTimeout(timer); timer = setTimeout(send, 150); };
      // PiP penceresinden çıkış: video oynamaya devam ediyorsa kullanıcı "sekmeye dön" düğmesine bastı;
      // duraklatıldıysa pencereyi kapattı.
      let lastLeave = 0;
      const left = el => {
        // Standart ve WebKit'e özel olay arka arkaya (yarım saniye arayla) gelir; bir kez işlenir.
        if (Date.now() - lastLeave < 1500) return;
        lastLeave = Date.now();
        if (Date.now() - exitingAt < 2000) { autoPiP = false; return; }
        autoPiP = false;
        setTimeout(() => {
          if (el && !el.paused && !el.ended) {
            try { window.webkit.messageHandlers.miraMedia.postMessage({ id, action: 'restore' }); } catch (e) {}
          }
        }, 120);
      };
      document.addEventListener('leavepictureinpicture', event => left(event.target), true);
      document.addEventListener('webkitpresentationmodechanged', event => {
        const el = event.target;
        let mode = null;
        try { mode = el.webkitPresentationMode; } catch (e) {}
        if (el.__miraMode === 'picture-in-picture' && mode === 'inline') left(el);
        el.__miraMode = mode;
        schedule();
      }, true);
      ['play', 'playing', 'pause', 'ended', 'volumechange', 'emptied', 'enterpictureinpicture', 'leavepictureinpicture'].forEach(type => {
        document.addEventListener(type, event => {
          const el = event.target;
          if (muted && type === 'play' && el && 'muted' in el && !el.muted) { el.muted = true; el.__miraMuted = true; }
          schedule();
        }, true);
      });
      window.addEventListener('pagehide', () => {
        try { window.webkit.messageHandlers.miraMedia.postMessage({ id, playing: false, audible: false, has: false }); } catch (e) {}
      });
      window.__miraMedia = {
        play() {
          const els = media();
          const target = els.find(e => e.paused && e.currentTime > 0 && !e.ended) || els.find(e => e.paused);
          if (target) target.play().catch(() => {});
        },
        pause() { media().forEach(e => e.pause()); },
        // Sekmeden çıkınca: en büyük, sesli ve oynayan video PiP'e alınır.
        enterPiP() {
          if (document.pictureInPictureElement) return;
          const area = e => { const r = e.getBoundingClientRect(); return r.width * r.height; };
          const candidates = media()
            .filter(e => e.tagName === 'VIDEO' && !e.paused && !e.ended && !e.muted && e.volume > 0 && e.videoWidth > 0)
            .sort((a, b) => area(b) - area(a));
          const video = candidates[0];
          if (!video || video.disablePictureInPicture) return;
          autoPiP = true;
          // Sekme ekrandan kalkarken WebKit videoyu bir an duraklatabiliyor: yalnızca bu ilk anda sürdür.
          // Daha sonra PiP penceresinde basılan duraklat düğmesine dokunulmaz.
          const requestedAt = Date.now();
          const resume = () => {
            video.removeEventListener('pause', resume);
            if (Date.now() - requestedAt < 1200) video.play().catch(() => {});
          };
          video.addEventListener('pause', resume);
          setTimeout(() => video.removeEventListener('pause', resume), 1300);
          const fallback = () => {
            try { video.webkitSetPresentationMode('picture-in-picture'); } catch (e) { autoPiP = false; }
          };
          if (video.requestPictureInPicture) video.requestPictureInPicture().catch(fallback); else fallback();
        },
        // Sekmeye dönünce: yalnızca Mira'nın açtığı PiP kapatılır.
        exitPiP() {
          if (!autoPiP) return;
          autoPiP = false;
          const el = document.pictureInPictureElement;
          if (el) {
            exitingAt = Date.now();
            document.exitPictureInPicture().catch(() => {
              try { el.webkitSetPresentationMode('inline'); } catch (e) {}
            });
          } else {
            // webkitSetPresentationMode ile açılan PiP pictureInPictureElement'te görünmeyebilir.
            media().forEach(v => {
              try {
                if (v.webkitPresentationMode === 'picture-in-picture') { exitingAt = Date.now(); v.webkitSetPresentationMode('inline'); }
              } catch (e) {}
            });
          }
        },
        setMuted(value) {
          muted = value;
          media().forEach(e => {
            if (value && !e.muted) { e.muted = true; e.__miraMuted = true; }
            else if (!value && e.__miraMuted) { e.muted = false; delete e.__miraMuted; }
          });
          schedule();
        },
      };
    })();
    """
}
