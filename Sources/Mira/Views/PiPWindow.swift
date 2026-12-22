import AppKit
import SwiftUI
import WebKit

/// Mira'nın kendi yüzen Liquid Glass PiP penceresi.
/// Mimari:
/// - `WKWebView` doğrudan saf AppKit kök görünümünde (`PiPRootView`) barındırılır; SwiftUI yeniden
///   çizimleri, animasyonları veya `NSHostingView` boyut hesapları `WKWebView`'e asla dokunmaz.
/// - Liquid Glass kontroller ve zaman çubuğu `sizingOptions = []` ile şeffaf üst katmanda durur.
/// - Panel, CSS video izolasyonu ve hedef en-boy oranı kesinleşip WebKit yeni boyutta kararlı
///   video karesini boyayana kadar `alphaValue = 0` tutulur; açılışta büyüme/küçülme asla olmaz.
@MainActor
final class PiPController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PiPController()

    @Published private(set) var activeTab: BrowserTab?
    private var returningTabID: UUID?
    private var panel: PiPPanel?
    private var videoContainer: NonInteractiveContainer?
    private var savedOrigin: NSPoint?
    private var savedWidth: CGFloat = 440
    private var currentRatio: CGFloat = 16.0 / 9.0
    private var openGeneration: Int = 0

    func isShowing(_ tab: BrowserTab) -> Bool {
        activeTab === tab
    }

    func isReturning(_ tab: BrowserTab) -> Bool {
        returningTabID == tab.id
    }

    func open(tab: BrowserTab, store: BrowserStore) {
        if activeTab === tab, let panel {
            panel.orderFront(nil)
            return
        }
        if let existing = activeTab, existing !== tab {
            close(tab: existing, pause: false, animated: false)
        }

        openGeneration += 1
        let gen = openGeneration
        returningTabID = nil

        // Önce activeTab'i ata ki WebViewContainer aynı anda webView'i geri çekmeye çalışmasın.
        activeTab = tab
        tab.webView.alphaValue = 0
        tab.webView.removeFromSuperview()

        let (panel, container) = makePanel(for: tab, store: store)
        self.panel = panel
        self.videoContainer = container
        panel.alphaValue = 0
        panel.orderFront(nil)

        Task { @MainActor [weak self, weak tab, weak panel] in
            guard let self, let tab, let panel else { return }

            // 1) CSS izolasyonunu uygula ve videonun gerçek en-boy oranını al.
            let result = await MediaCenter.runAsync("enterInlinePiP()", in: nil, of: tab.webView)
            guard self.openGeneration == gen, self.activeTab === tab, self.panel === panel else { return }

            if let dict = result as? [String: Any], let rawRatio = dict["ratio"] as? Double, rawRatio.isFinite, rawRatio > 0.2 {
                let clamped = CGFloat(min(2.35, max(0.5625, rawRatio)))
                self.applyAspectRatio(clamped, to: panel)
            } else {
                self.applyAspectRatio(16.0 / 9.0, to: panel)
            }

            // 2) Panel hâlâ tamamen görünmezken (alpha 0) WebKit'in son boyutta yerleşmesini
            // ve sayfanın yeniden boyutlanma tepkilerinin durulmasını bekle (2 rAF + kısa tampon).
            _ = try? await tab.webView.callAsyncJavaScript(
                "return await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => r(true), 120))));",
                contentWorld: MediaCenter.world
            )
            guard self.openGeneration == gen, self.activeTab === tab, self.panel === panel else { return }

            // 3) Video kesin boyutta hazır: hiçbir boyut/ölçek değişimi olmadan yumuşakça görünür kıl.
            tab.webView.alphaValue = 1
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }, completionHandler: nil)
        }
    }

    func close(tab: BrowserTab? = nil, pause: Bool = false, animated: Bool = true) {
        guard let current = activeTab else { return }
        if let tab, tab !== current { return }

        openGeneration += 1

        if let frame = panel?.frame {
            savedOrigin = frame.origin
            savedWidth = max(280, min(820, frame.width))
        }

        if pause {
            current.setMediaPlaying(false)
        }

        let closingPanel = panel
        let closingContainer = videoContainer
        panel = nil
        videoContainer = nil

        // Kapatma (X): panel yumuşakça sönüp kaybolduktan sonra WebView temizlenir;
        // activeTab animasyon bitene kadar korunur ki WebViewContainer erken geri çekip siyah flaş oluşturmasın.
        if pause, animated, let closingPanel {
            closingPanel.delegate = nil
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                closingPanel.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    MediaCenter.run("exitInlinePiP()", in: nil, of: current.webView)
                    if let closingContainer, current.webView.superview === closingContainer {
                        current.webView.removeFromSuperview()
                    }
                    current.webView.alphaValue = 1
                    closingPanel.contentView = nil
                    closingPanel.orderOut(nil)
                    if self.activeTab === current { self.activeTab = nil }
                }
            }
            return
        }

        // Sekmeye dönüş: WebView ana pencerede eski boyutuna dönüp sayfa CSS'i geri gelene dek
        // kısa süre gizli tutulur, sonra yumuşakça belirir (büyüme/küçülme flaşı sıfır).
        let isSelectedInMain = current.store?.selectedID == current.id
            || (current.store?.activeSplit.map { $0.leading.id == current.id || $0.trailing.id == current.id } ?? false)
        if isSelectedInMain {
            returningTabID = current.id
            current.webView.alphaValue = 0
        } else {
            current.webView.alphaValue = 1
        }
        MediaCenter.run("exitInlinePiP()", in: nil, of: current.webView)

        if let closingPanel {
            closingPanel.delegate = nil
            if let closingContainer, current.webView.superview === closingContainer {
                current.webView.removeFromSuperview()
            }
            closingPanel.contentView = nil
            closingPanel.orderOut(nil)
        }

        activeTab = nil
        guard isSelectedInMain else { return }
        let targetID = current.id
        Task { @MainActor [weak self, weak current] in
            guard let current else { return }
            if current.webView.window != nil {
                _ = try? await current.webView.callAsyncJavaScript(
                    "return await new Promise(r => { const t = setTimeout(() => r(true), 180); requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => { clearTimeout(t); r(true); }, 80))); });",
                    contentWorld: MediaCenter.world
                )
            }
            guard !PiPController.shared.isShowing(current) else { return }
            if self?.returningTabID == targetID {
                self?.returningTabID = nil
            }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                current.webView.animator().alphaValue = 1
            }, completionHandler: nil)
        }
    }

    func returnToTab(store: BrowserStore) {
        guard let tab = activeTab else { return }
        close(tab: tab, pause: false, animated: false)
        store.returnFromPictureInPicture(to: tab)
    }

    private func applyAspectRatio(_ ratio: CGFloat, to panel: PiPPanel) {
        currentRatio = ratio
        panel.aspectRatio = NSSize(width: ratio * 100, height: 100)
        let targetWidth = max(280, min(820, savedWidth))
        let targetHeight = max(158, min(600, (targetWidth / ratio).rounded()))
        let size = NSSize(width: targetWidth, height: targetHeight)
        let origin = clampedOrigin(savedOrigin ?? defaultOrigin(for: size), size: size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func makePanel(for tab: BrowserTab, store: BrowserStore) -> (PiPPanel, NonInteractiveContainer) {
        let initialSize = NSSize(width: savedWidth, height: (savedWidth / currentRatio).rounded())
        let origin = clampedOrigin(savedOrigin ?? defaultOrigin(for: initialSize), size: initialSize)
        let panel = PiPPanel(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.identifier = NSUserInterfaceItemIdentifier("MiraPiP")
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Pencere sürükleme yalnızca arka plan etkileşim yüzeyinden yapılır; zaman çubuğuyla çakışmaz.
        panel.isMovableByWindowBackground = false
        panel.minSize = NSSize(width: 280, height: 158)
        panel.maxSize = NSSize(width: 820, height: 600)
        panel.aspectRatio = NSSize(width: currentRatio * 100, height: 100)
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.onKey = { [weak self, weak tab] keyCode in
            guard let tab else { return false }
            switch keyCode {
            case 49: tab.toggleMediaPlaying(); return true // Space
            case 123: tab.seekMedia(by: -10); return true  // Left arrow
            case 124: tab.seekMedia(by: 10); return true   // Right arrow
            case 53: self?.close(tab: tab, pause: true, animated: true); return true // Esc
            default: return false
            }
        }

        let rootView = NSView(frame: NSRect(origin: .zero, size: initialSize))
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.black.cgColor
        rootView.layer?.cornerRadius = 18
        rootView.layer?.cornerCurve = .continuous
        rootView.layer?.masksToBounds = true

        // 1. Katman: Saf AppKit video konteyneri (SwiftUI yeniden çizimlerinden tamamen bağımsız).
        let videoHost = NonInteractiveContainer()
        videoHost.wantsLayer = true
        videoHost.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(videoHost)

        let webView = tab.webView
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        videoHost.addSubview(webView)

        // 2. Katman: Şeffaf Liquid Glass kontrol katmanı (`sizingOptions = []` ile pencereyi asla yeniden boyutlandırmaz).
        let overlay = PiPControlsOverlay(
            tab: tab,
            onReturn: { [weak self] in self?.returnToTab(store: store) },
            onClose: { [weak self, weak tab] in self?.close(tab: tab, pause: true, animated: true) }
        )
        let controlsHosting = NSHostingView(rootView: overlay)
        controlsHosting.sizingOptions = []
        controlsHosting.wantsLayer = true
        controlsHosting.layer?.backgroundColor = NSColor.clear.cgColor
        controlsHosting.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(controlsHosting)

        NSLayoutConstraint.activate([
            videoHost.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            videoHost.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            videoHost.topAnchor.constraint(equalTo: rootView.topAnchor),
            videoHost.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            webView.leadingAnchor.constraint(equalTo: videoHost.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: videoHost.trailingAnchor),
            webView.topAnchor.constraint(equalTo: videoHost.topAnchor),
            webView.bottomAnchor.constraint(equalTo: videoHost.bottomAnchor),

            controlsHosting.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            controlsHosting.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            controlsHosting.topAnchor.constraint(equalTo: rootView.topAnchor),
            controlsHosting.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
        ])

        panel.contentView = rootView
        return (panel, videoHost)
    }

    private func defaultOrigin(for size: NSSize) -> NSPoint {
        let screen = NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" })?.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return NSPoint(x: 40, y: 40) }
        return NSPoint(x: visible.maxX - size.width - 24, y: visible.minY + 24)
    }

    private func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(origin) })
            ?? NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" })?.screen
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return origin }
        let x = min(max(visible.minX + 12, origin.x), max(visible.minX + 12, visible.maxX - size.width - 12))
        let y = min(max(visible.minY + 12, origin.y), max(visible.minY + 12, visible.maxY - size.height - 12))
        return NSPoint(x: x, y: y)
    }

    func windowDidMove(_ notification: Notification) {
        if let frame = panel?.frame { savedOrigin = frame.origin }
    }

    func windowDidResize(_ notification: Notification) {
        if let frame = panel?.frame {
            savedOrigin = frame.origin
            savedWidth = max(280, min(820, frame.width))
        }
    }
}

private final class PiPPanel: NSPanel {
    var onKey: ((UInt16) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if onKey?(event.keyCode) == true { return }
        super.keyDown(with: event)
    }
}

private final class NonInteractiveContainer: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Şeffaf SwiftUI Liquid Glass Kontrol Katmanı

private struct PiPControlsOverlay: View {
    @ObservedObject var tab: BrowserTab
    let onReturn: () -> Void
    let onClose: () -> Void

    @ViewState private var isHovered = false
    @ViewState private var isScrubbing = false
    @ViewState private var scrubFraction: Double = 0
    @ViewState private var hoverFraction: Double? = nil
    @ViewState private var pendingSeekTime: Double? = nil
    @ViewState private var pendingSeekExpiresAt: Date = .distantPast
    @ViewState private var lastLiveSeekAt: Date = .distantPast
    @ViewState private var seekBurst: SeekBurst? = nil
    @ViewState private var panelWidth: CGFloat = 440

    private struct SeekBurst: Equatable {
        let id = UUID()
        let delta: Int
    }

    private var duration: Double {
        tab.media?.duration ?? 0
    }

    private var displayedTime: Double {
        let dur = duration
        if isScrubbing, dur > 0 {
            return scrubFraction * dur
        }
        if let pending = pendingSeekTime, Date() < pendingSeekExpiresAt {
            return pending
        }
        return tab.media?.currentTime ?? 0
    }

    private var progress: Double {
        if isScrubbing { return scrubFraction }
        guard duration > 0 else { return 0 }
        return min(1, max(0, displayedTime / duration))
    }

    private var controlsVisible: Bool {
        isHovered || isScrubbing
    }

    var body: some View {
        ZStack {
            // Video arka planı: sürükleyince pencereyi taşır, çift tıklayınca oynat/duraklatır,
            // pencere odakta olmasa bile (.activeAlways) fare girişini algılayıp kontrolleri gösterir.
            PiPBackgroundInteractionView(
                onHover: { hovering in
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        isHovered = hovering
                    }
                },
                onDoubleClick: {
                    tab.toggleMediaPlaying()
                }
            )

            // İleri/geri sarma anında beliren cam geri bildirim hapı (-10s / +10s)
            if let burst = seekBurst {
                HStack {
                    if burst.delta > 0 { Spacer() }
                    HStack(spacing: 5) {
                        Image(systemName: burst.delta < 0 ? "gobackward.10" : "goforward.10")
                            .font(.system(size: 13, weight: .semibold))
                        Text(burst.delta < 0 ? "\(burst.delta)s" : "+\(burst.delta)s")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.45 : 0))
                    .environment(\.colorScheme, .dark)
                    .padding(.horizontal, 20)
                    if burst.delta < 0 { Spacer() }
                }
                .allowsHitTesting(false)
                .transition(.scale(scale: 0.82).combined(with: .opacity))
            }

            // Üzerine gelince yumuşak karartma ve Liquid Glass kontroller yay animasyonuyla belirir.
            ZStack {
                LinearGradient(
                    colors: [.black.opacity(0.46), .clear, .clear, .black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBar
                        .offset(y: controlsVisible ? 0 : -6)
                    Spacer()
                    centerControls
                        .scaleEffect(controlsVisible ? 1 : 0.9)
                    Spacer()
                    if duration > 0 {
                        timelineBar
                            .offset(y: controlsVisible ? 0 : 8)
                    }
                }
                .padding(11)
            }
            .opacity(controlsVisible ? 1 : 0)
            .allowsHitTesting(controlsVisible)
            .animation(.spring(response: 0.28, dampingFraction: 0.84), value: controlsVisible)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { panelWidth = $0 }
        .onChange(of: tab.media?.currentTime ?? 0) {
            guard let pending = pendingSeekTime else { return }
            let live = tab.media?.currentTime ?? 0
            if abs(live - pending) < 1.8 || Date() >= pendingSeekExpiresAt {
                pendingSeekTime = nil
            }
        }
        .onKeyPress(.space) {
            tab.toggleMediaPlaying()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            triggerRelativeSeek(-10)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            triggerRelativeSeek(10)
            return .handled
        }
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
    }

    private var topBar: some View {
        HStack(spacing: 7) {
            PiPGlassButton(icon: "xmark", size: 28, iconSize: 10.5, help: "Close Picture in Picture", action: onClose)

            if panelWidth >= 340, let title = (tab.media?.title ?? tab.title) as String?, !title.isEmpty {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.36 : 0))
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
            }

            Spacer(minLength: 4)

            PiPGlassButton(
                icon: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                size: 28,
                iconSize: 11,
                help: tab.isMuted ? "Unmute" : "Mute"
            ) {
                tab.setMuted(!tab.isMuted)
            }
            PiPGlassButton(icon: "pip.exit", size: 28, iconSize: 11.5, help: "Return to tab", action: onReturn)
        }
    }

    private var centerControls: some View {
        HStack(spacing: 16) {
            PiPGlassButton(icon: "gobackward.10", size: 36, iconSize: 14.5, help: "Back 10 seconds") {
                triggerRelativeSeek(-10)
            }
            PiPGlassButton(
                icon: tab.media?.isPlaying == true ? "pause.fill" : "play.fill",
                size: 48,
                iconSize: 19,
                help: tab.media?.isPlaying == true ? "Pause" : "Play"
            ) {
                tab.toggleMediaPlaying()
            }
            PiPGlassButton(icon: "goforward.10", size: 36, iconSize: 14.5, help: "Forward 10 seconds") {
                triggerRelativeSeek(10)
            }
        }
    }

    /// Sabit genişlikli zaman etiketleri, yüzen zaman balonu ve iyimser sarma kilidiyle
    /// ışınlanmadan çalışan Liquid Glass zaman çubuğu.
    private var timelineBar: some View {
        let labelWidth: CGFloat = duration >= 3600 ? 50 : 36
        let remainingWidth: CGFloat = duration >= 3600 ? 56 : 42

        return HStack(spacing: 8) {
            Text(formatTime(displayedTime))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.94))
                .frame(width: labelWidth, alignment: .trailing)

            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                let filled = width * progress
                let isTrackActive = isScrubbing || hoverFraction != nil
                let trackHeight: CGFloat = isScrubbing ? 6.5 : (hoverFraction != nil ? 5.5 : 4)
                let thumbSize: CGFloat = isScrubbing ? 14 : (hoverFraction != nil ? 11.5 : 9.5)
                let thumbX = min(max(0, filled - thumbSize / 2), max(0, width - thumbSize))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(isTrackActive ? 0.30 : 0.22))
                        .frame(height: trackHeight)

                    if let hover = hoverFraction, !isScrubbing {
                        Capsule()
                            .fill(.white.opacity(0.24))
                            .frame(width: max(4, width * hover), height: trackHeight)
                    }

                    Capsule()
                        .fill(.white)
                        .frame(width: max(4, filled), height: trackHeight)

                    Circle()
                        .fill(.white)
                        .frame(width: thumbSize, height: thumbSize)
                        .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
                        .offset(x: thumbX)
                }
                .frame(width: width, height: 22)
                .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isTrackActive)
                .overlay(alignment: .topLeading) {
                    if let previewFrac = isScrubbing ? scrubFraction : hoverFraction, duration > 0 {
                        let pillWidth: CGFloat = duration >= 3600 ? 54 : 44
                        let pillX = min(max(0, width * previewFrac - pillWidth / 2), max(0, width - pillWidth))
                        Text(formatTime(previewFrac * duration))
                            .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: pillWidth, height: 22)
                            .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.62 : 0))
                            .environment(\.colorScheme, .dark)
                            .offset(x: pillX, y: -32)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.86, anchor: .bottom)))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hoverFraction = min(1, max(0, location.x / width))
                    case .ended:
                        hoverFraction = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let fraction = min(1, max(0, value.location.x / width))
                            if !isScrubbing { isScrubbing = true }
                            scrubFraction = fraction
                            let now = Date()
                            if duration > 0, now.timeIntervalSince(lastLiveSeekAt) >= 0.15 {
                                lastLiveSeekAt = now
                                tab.seekMedia(to: fraction * duration)
                            }
                        }
                        .onEnded { value in
                            let fraction = min(1, max(0, value.location.x / width))
                            let target = fraction * duration
                            pendingSeekTime = target
                            pendingSeekExpiresAt = Date().addingTimeInterval(1.25)
                            scrubFraction = fraction
                            isScrubbing = false
                            tab.seekMedia(to: target)
                        }
                )
            }
            .frame(height: 22)

            Text("-\(formatTime(max(0, duration - displayedTime)))")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.80))
                .frame(width: remainingWidth, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.42 : 0))
        .environment(\.colorScheme, .dark)
    }

    private func triggerRelativeSeek(_ delta: Int) {
        let base = displayedTime
        let target = max(0, min(duration > 0 ? duration : base + Double(max(0, delta)), base + Double(delta)))
        pendingSeekTime = target
        pendingSeekExpiresAt = Date().addingTimeInterval(1.1)
        tab.seekMedia(to: target)

        let burst = SeekBurst(delta: delta)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
            seekBurst = burst
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            if seekBurst?.id == burst.id {
                withAnimation(.easeOut(duration: 0.22)) {
                    seekBurst = nil
                }
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}

private struct PiPGlassButton: View {
    let icon: String
    let size: CGFloat
    let iconSize: CGFloat
    let help: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            buttonSurface
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .onHover { value in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) { hovering = value }
        }
        .tooltip(help)
    }

    @ViewBuilder
    private var buttonSurface: some View {
        let symbol = Image(systemName: icon)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .contentTransition(.symbolEffect(.replace))
            .scaleEffect(hovering ? 1.05 : 1)

        if #available(macOS 26.0, *) {
            symbol
                .glassEffect(.regular.tint(.black.opacity(hovering ? 0.48 : 0.34)).interactive(), in: .circle)
                .contentShape(Circle())
        } else {
            symbol
                .background(Circle().fill(.black.opacity(hovering ? 0.58 : 0.38)))
                .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.34 : 0.16), lineWidth: 0.6))
                .contentShape(Circle())
        }
    }
}

/// PiP penceresi odakta olmasa bile fare girişini algılar, video üzerinden pencereyi
/// yumuşakça sürüklemeyi sağlar ve çift tıklamayla oynat/duraklatır.
private struct PiPBackgroundInteractionView: NSViewRepresentable {
    let onHover: (Bool) -> Void
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> InteractionView {
        let view = InteractionView()
        view.onHover = onHover
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ view: InteractionView, context: Context) {
        view.onHover = onHover
        view.onDoubleClick = onDoubleClick
    }

    final class InteractionView: NSView {
        var onHover: ((Bool) -> Void)?
        var onDoubleClick: (() -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            ))
        }

        override func mouseEntered(with event: NSEvent) {
            onHover?(true)
        }

        override func mouseExited(with event: NSEvent) {
            guard let window else { onHover?(false); return }
            let loc = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if !bounds.contains(loc) {
                onHover?(false)
            }
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick?()
                return
            }
            window?.performDrag(with: event)
        }
    }
}
