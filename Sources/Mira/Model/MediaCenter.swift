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
    var currentTime: Double = 0
    var duration: Double = 0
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
    var currentTime: Double
    var duration: Double
    var title: String?
    var artist: String?
    var artworkURL: URL?
}

/// Sayfalara ayrı bir JavaScript dünyasında küçük bir betik ekler; betik video ve ses
/// öğelerinin olaylarını dinleyip durumu bildirir, oynat/duraklat, sarma, sessize alma ve
/// Mira'nın kendi cam PiP penceresi için videoyu tam ekrana yerleştirme komutlarını uygular.
@MainActor
final class MediaCenter: NSObject, WKScriptMessageHandler {
    static let shared = MediaCenter()
    static let world = WKContentWorld.world(name: "MiraMedia")
    private static let handlerName = "miraMedia"

    weak var store: BrowserStore?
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
            currentTime: body["time"] as? Double ?? 0,
            duration: body["duration"] as? Double ?? 0,
            title: (body["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            artist: (body["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            artworkURL: (body["artwork"] as? String).flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        )
        tab.updateMedia(frameID: id, media)
    }

    static func run(_ command: String, in frame: WKFrameInfo?, of webView: WKWebView) {
        webView.evaluateJavaScript(
            "window.__miraMedia && window.__miraMedia.\(command)", in: frame, in: world, completionHandler: nil
        )
    }

    static func runAsync(_ command: String, in frame: WKFrameInfo? = nil, of webView: WKWebView) async -> Any? {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript("window.__miraMedia && window.__miraMedia.\(command)", in: frame, in: world) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
    }

    private static let script = """
    (() => {
      if (window.__miraMedia) return;
      const id = Math.random().toString(36).slice(2) + Date.now().toString(36);
      let muted = false;
      let autoPiP = false;
      let exitingAt = 0;
      let inlineVideo = null;
      let inlineStyle = null;
      let savedScroll = null;
      let pipObserver = null;
      const media = () => Array.from(document.querySelectorAll('video, audio'));
      const nativePipEl = () => document.pictureInPictureElement
        || media().find(e => { try { return e.webkitPresentationMode === 'picture-in-picture'; } catch (x) { return false; } })
        || null;
      const activeVideo = () => {
        if (inlineVideo && inlineVideo.isConnected) return inlineVideo;
        const np = nativePipEl();
        if (np) return np;
        const area = e => { const r = e.getBoundingClientRect(); return r.width * r.height; };
        const vids = media().filter(e => e.tagName === 'VIDEO' && e.videoWidth > 0);
        const playing = vids.filter(e => !e.paused && !e.ended).sort((a, b) => area(b) - area(a));
        if (playing[0]) return playing[0];
        return vids.sort((a, b) => area(b) - area(a))[0] || null;
      };
      const send = () => {
        const els = media();
        const running = els.filter(e => !e.paused && !e.ended);
        const playing = running.length > 0;
        const audible = running.some(e => !e.muted && e.volume > 0);
        const video = running.some(e => e.tagName === 'VIDEO' && !e.muted && e.volume > 0 && e.videoWidth > 0);
        const inInline = !!(inlineVideo && inlineVideo.isConnected);
        const pip = inInline || !!nativePipEl();
        const has = els.some(e => (playing && !e.paused) || (e.currentTime > 0 && !e.ended && (e.duration || 0) > 0));
        const primary = activeVideo() || running[0] || els[0] || null;
        const time = primary && Number.isFinite(primary.currentTime) ? primary.currentTime : 0;
        const duration = primary && Number.isFinite(primary.duration) && primary.duration > 0 ? primary.duration : 0;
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
          window.webkit.messageHandlers.miraMedia.postMessage({ id, playing, audible, has, video, pip, time, duration, title, artist, artwork });
        } catch (e) {}
      };
      let timer = null;
      const schedule = () => { clearTimeout(timer); timer = setTimeout(send, 100); };
      let lastTimeTick = 0;

      // Mira'nın özel cam PiP penceresi için: videoyu DOM'dan koparmadan (YouTube/MSE akışını
      // sıfırlamadan) sayfanın tamamını gizleyip yalnızca videoyu tam pencereye sabitler;
      // çıkışta kaydırma konumunu ve tüm stilleri eksiksiz geri alır.
      function markVideoTree(video) {
        document.documentElement.setAttribute('data-mira-pip-root', '1');
        video.setAttribute('data-mira-pip-video', '1');
        let node = video.parentElement;
        while (node && node.nodeType === 1) {
          node.setAttribute('data-mira-pip-anc', '1');
          node = node.parentElement;
        }
      }

      function enterInlinePiP() {
        const video = activeVideo();
        if (!video) return { ok: false, ratio: 16 / 9 };
        if (inlineVideo === video && inlineStyle && inlineStyle.isConnected) {
          const r = (video.videoWidth > 0 && video.videoHeight > 0) ? (video.videoWidth / video.videoHeight) : (16 / 9);
          return { ok: true, ratio: r };
        }
        exitInlinePiP(true);
        savedScroll = { x: window.scrollX || 0, y: window.scrollY || 0 };
        inlineVideo = video;
        markVideoTree(video);

        inlineStyle = document.createElement('style');
        inlineStyle.setAttribute('data-mira-pip-style', '1');
        inlineStyle.textContent = `
          html[data-mira-pip-root="1"],
          html[data-mira-pip-root="1"] body {
            overflow: hidden !important;
            background: #000 !important;
            background-color: #000 !important;
            margin: 0 !important;
            padding: 0 !important;
            width: 100% !important;
            height: 100% !important;
            max-width: 100% !important;
            max-height: 100% !important;
            min-width: 0 !important;
            min-height: 0 !important;
            transition: none !important;
            animation: none !important;
          }
          html[data-mira-pip-root="1"] *,
          html[data-mira-pip-root="1"] *::before,
          html[data-mira-pip-root="1"] *::after {
            visibility: hidden !important;
            pointer-events: none !important;
            transition: none !important;
            animation: none !important;
          }
          html[data-mira-pip-root="1"] [data-mira-pip-anc="1"] {
            position: static !important;
            transform: none !important;
            filter: none !important;
            backdrop-filter: none !important;
            -webkit-backdrop-filter: none !important;
            perspective: none !important;
            will-change: auto !important;
            clip-path: none !important;
            clip: auto !important;
            mask: none !important;
            -webkit-mask: none !important;
            contain: none !important;
            isolation: auto !important;
            overflow: visible !important;
            z-index: auto !important;
            opacity: 1 !important;
            visibility: hidden !important;
            background: transparent !important;
            border: none !important;
            box-shadow: none !important;
            transition: none !important;
            animation: none !important;
          }
          html[data-mira-pip-root="1"] video[data-mira-pip-video="1"] {
            position: fixed !important;
            inset: 0 !important;
            left: 0 !important;
            top: 0 !important;
            right: 0 !important;
            bottom: 0 !important;
            width: 100% !important;
            height: 100% !important;
            max-width: 100% !important;
            max-height: 100% !important;
            min-width: 100% !important;
            min-height: 100% !important;
            margin: 0 !important;
            padding: 0 !important;
            border: none !important;
            border-radius: 0 !important;
            transform: none !important;
            filter: none !important;
            clip-path: none !important;
            transition: none !important;
            animation: none !important;
            object-fit: contain !important;
            background: #000 !important;
            z-index: 2147483647 !important;
            visibility: visible !important;
            opacity: 1 !important;
            pointer-events: none !important;
          }
        `;
        (document.head || document.documentElement).appendChild(inlineStyle);
        void video.offsetWidth;

        if (pipObserver) { pipObserver.disconnect(); pipObserver = null; }
        pipObserver = new MutationObserver(() => {
          if (!inlineVideo) return;
          if (!inlineVideo.isConnected) {
            const next = activeVideo();
            if (next) {
              document.querySelectorAll('[data-mira-pip-video]').forEach(el => el.removeAttribute('data-mira-pip-video'));
              document.querySelectorAll('[data-mira-pip-anc]').forEach(el => el.removeAttribute('data-mira-pip-anc'));
              inlineVideo = next;
              markVideoTree(next);
            }
          } else {
            let needsMark = inlineVideo.getAttribute('data-mira-pip-video') !== '1';
            if (!needsMark && inlineVideo.parentElement && inlineVideo.parentElement.getAttribute('data-mira-pip-anc') !== '1') needsMark = true;
            if (needsMark) {
              document.querySelectorAll('[data-mira-pip-anc]').forEach(el => el.removeAttribute('data-mira-pip-anc'));
              markVideoTree(inlineVideo);
            }
          }
        });
        pipObserver.observe(document.documentElement, { childList: true, subtree: true });

        send();
        const ratio = (video.videoWidth > 0 && video.videoHeight > 0) ? (video.videoWidth / video.videoHeight) : (16 / 9);
        return { ok: true, ratio };
      }

      function exitInlinePiP(silent) {
        if (pipObserver) { pipObserver.disconnect(); pipObserver = null; }
        if (inlineStyle) { inlineStyle.remove(); inlineStyle = null; }
        document.querySelectorAll('style[data-mira-pip-style]').forEach(el => el.remove());
        document.documentElement.removeAttribute('data-mira-pip-root');
        document.querySelectorAll('[data-mira-pip-video]').forEach(el => el.removeAttribute('data-mira-pip-video'));
        document.querySelectorAll('[data-mira-pip-anc]').forEach(el => el.removeAttribute('data-mira-pip-anc'));
        inlineVideo = null;
        if (savedScroll) {
          const pos = savedScroll;
          savedScroll = null;
          requestAnimationFrame(() => window.scrollTo(pos.x, pos.y));
        }
        if (!silent) send();
      }

      let lastLeave = 0;
      const leftNative = el => {
        if (Date.now() - lastLeave < 1200) return;
        lastLeave = Date.now();
        if (Date.now() - exitingAt < 1800) { autoPiP = false; send(); return; }
        autoPiP = false;
        send();
        setTimeout(() => {
          if (el && !el.paused && !el.ended) {
            try { window.webkit.messageHandlers.miraMedia.postMessage({ id, action: 'restore' }); } catch (e) {}
          }
        }, 120);
      };
      document.addEventListener('leavepictureinpicture', event => leftNative(event.target), true);
      document.addEventListener('webkitpresentationmodechanged', event => {
        const el = event.target;
        let mode = null;
        try { mode = el.webkitPresentationMode; } catch (e) {}
        if (el.__miraMode === 'picture-in-picture' && mode === 'inline') leftNative(el);
        el.__miraMode = mode;
        schedule();
      }, true);

      ['play', 'playing', 'pause', 'ended', 'volumechange', 'emptied', 'seeked', 'durationchange', 'loadedmetadata', 'timeupdate'].forEach(type => {
        document.addEventListener(type, event => {
          const el = event.target;
          if (muted && (type === 'play' || type === 'volumechange') && el && 'muted' in el && !el.muted) {
            el.muted = true; el.__miraMuted = true;
          }
          if (type === 'timeupdate') {
            if (!inlineVideo || el !== inlineVideo) return;
            const now = Date.now();
            if (now - lastTimeTick >= 220) { lastTimeTick = now; send(); }
            return;
          }
          schedule();
        }, true);
      });

      window.addEventListener('pagehide', () => {
        exitInlinePiP(true);
        try { window.webkit.messageHandlers.miraMedia.postMessage({ id, playing: false, audible: false, has: false, pip: false, time: 0, duration: 0 }); } catch (e) {}
      });

      const activeMedia = () => {
        if (inlineVideo && inlineVideo.isConnected) return inlineVideo;
        const np = nativePipEl();
        if (np) return np;
        const running = media().filter(e => !e.paused && !e.ended);
        if (running.length) {
          const runningVideo = running.find(e => e.tagName === 'VIDEO' && e.videoWidth > 0);
          return runningVideo || running[0];
        }
        return activeVideo() || media().find(e => e.currentTime > 0 && !e.ended) || media()[0] || null;
      };

      window.__miraMedia = {
        play() {
          const target = activeMedia() || media().find(e => e.paused);
          if (target) target.play().catch(() => {});
          schedule();
        },
        pause() {
          const running = media().filter(e => !e.paused && !e.ended);
          if (running.length) running.forEach(e => e.pause());
          else { const target = activeVideo(); if (target) target.pause(); }
          schedule();
        },
        seek(delta) {
          const target = activeMedia();
          if (!target || !Number.isFinite(delta)) return;
          const dur = Number.isFinite(target.duration) && target.duration > 0 ? target.duration : (target.currentTime || 0) + Math.max(0, delta);
          target.currentTime = Math.max(0, Math.min(dur, (target.currentTime || 0) + delta));
          send();
        },
        seekTo(seconds) {
          const target = activeMedia();
          if (!target || !Number.isFinite(seconds)) return;
          const dur = Number.isFinite(target.duration) && target.duration > 0 ? target.duration : seconds;
          target.currentTime = Math.max(0, Math.min(dur, seconds));
          send();
        },
        enterInlinePiP() { return enterInlinePiP(); },
        exitInlinePiP() { exitInlinePiP(false); },
        enterPiP() {
          if (nativePipEl()) return;
          const video = activeVideo();
          if (!video || video.disablePictureInPicture) return;
          autoPiP = true;
          const tryW3C = () => { if (video.requestPictureInPicture) video.requestPictureInPicture().catch(() => { autoPiP = false; }); };
          if (typeof video.webkitSetPresentationMode === 'function') {
            try { video.webkitSetPresentationMode('picture-in-picture'); } catch (e) { tryW3C(); }
          } else { tryW3C(); }
        },
        exitPiP() {
          exitInlinePiP(false);
          if (!autoPiP) return;
          autoPiP = false;
          const el = nativePipEl();
          if (!el) return;
          exitingAt = Date.now();
          if (el.webkitPresentationMode === 'picture-in-picture') { try { el.webkitSetPresentationMode('inline'); return; } catch (e) {} }
          if (document.pictureInPictureElement === el) document.exitPictureInPicture().catch(() => {});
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
