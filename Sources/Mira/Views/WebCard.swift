import SwiftUI
import UniformTypeIdentifiers

/// Web içeriğinin oturduğu kart. Bölünmüş görünümde iki kart yan yana durur.
struct WebCard: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SidebarDrag.shared.webFrame = $0 }
            .overlay {
                if let side = store.splitDropSide {
                    SplitDropPreview(side: side)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
            .overlay {
                // WKWebView sürüklemeleri kendisi yakalıyor; sekme sürüklenirken üstüne AppKit bırakma katmanı konur.
                if store.draggingTabID != nil, store.canDropIntoSplit(store.draggingTab) {
                    TabDropCatcher(store: store)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        let panes = visiblePanes
        if panes.isEmpty {
            EmptyCard()
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .cardChrome(isFocused: false, showsFocus: false)
        } else {
            PaneLayout(panes: panes)
        }
    }

    /// Tek sayfa da bölünmüş görünüm de aynı düzende çizilir; böylece sayfa yerinden kopmadan küçülüp büyür.
    private var visiblePanes: [BrowserTab] {
        if let split = store.activeSplit { return [split.leading, split.trailing] }
        return store.selectedTab.map { [$0] } ?? []
    }
}

private struct PaneLayout: View {
    let panes: [BrowserTab]
    @EnvironmentObject private var store: BrowserStore
    private let gap: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let isSplit = panes.count == 2
            let ratio = isSplit ? (store.split?.ratio ?? 0.5) : 1
            let available = proxy.size.width - (isSplit ? gap : 0)
            HStack(spacing: isSplit ? gap : 0) {
                ForEach(Array(panes.enumerated()), id: \.element.id) { index, tab in
                    let isFocused = !isSplit || store.selectedID == tab.id
                    WebPane(tab: tab, isFocused: isFocused)
                        .cardChrome(isFocused: isFocused, showsFocus: isSplit)
                        .overlay(alignment: .top) {
                            if isSplit {
                                SplitPaneBar(tab: tab)
                                    .padding(.top, 6)
                                    .transition(.opacity)
                            }
                        }
                        .frame(width: isSplit ? (index == 0 ? available * ratio : available * (1 - ratio)) : available)
                        // Bölünmeye giren sayfa, bırakma önizlemesinin olduğu yerde belirir; çıkan sayfa sönerek kaybolur.
                        // Sıradan sekme geçişlerinde animasyon olmaz.
                        .transition(isSplit
                            ? .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)),
                                          removal: .opacity.combined(with: .scale(scale: 0.97)))
                            : .identity)
                }
            }
            .overlay(alignment: .leading) {
                if isSplit {
                    Color.clear
                        .frame(width: gap)
                        .contentShape(Rectangle())
                        .pointerStyle(.columnResize)
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .named("split"))
                                .onChanged { value in store.setSplitRatio((value.location.x - gap / 2) / available) }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(BrowserStore.spring) { store.setSplitRatio(0.5) }
                        }
                        .offset(x: available * ratio)
                        .tooltip("Drag to resize, double-click to even out")
                }
            }
            .coordinateSpace(name: "split")
        }
    }
}

/// Bölünmüş görünümde her sayfanın üstündeki tutamak; üzerine gelince düğmelere açılır.
private struct SplitPaneBar: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        HStack(spacing: 2) {
            if isHovered {
                BarButton(systemName: "arrow.left.arrow.right", help: "Swap sides") { store.swapSplit() }
                BarButton(systemName: "arrow.up.left.and.arrow.down.right", help: "Make this page full width (close split)") {
                    store.expandSplitPane(tab)
                }
                BarButton(systemName: "xmark", help: "Close this tab") { store.close(tab) }
                    .transition(.opacity)
            } else {
                Capsule()
                    .fill(.primary.opacity(0.45))
                    .frame(width: 26, height: 4)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, isHovered ? 4 : 9)
        .frame(height: isHovered ? 30 : 14)
        .glassCapsule()
        .padding(6)
        .contentShape(Rectangle())
        // Web sayfası fare hareketini kendisi aldığı için SwiftUI onHover burada çalışmıyor; AppKit izleme alanı kullanılır.
        .background(HoverTracker { hovering in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { isHovered = hovering }
        })
    }
}

/// Web görünümünün üstünde de çalışan fare giriş/çıkış izleyici; tıklamaları engellemez.
struct HoverTracker: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackerView {
        let view = TrackerView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackerView, context: Context) {
        view.onChange = onChange
    }

    final class TrackerView: NSView {
        var onChange: ((Bool) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct BarButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 24)
                .background(Capsule().fill(.primary.opacity(isHovered ? 0.12 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.primary)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(help)
    }
}

/// Tek bir sayfa: web görünümü + (odaktaysa) sayfada bul kutusu.
private struct WebPane: View {
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var assistant = AIPresence.shared
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        WebViewContainer(
            tab: tab,
            theme: store.theme,
            shouldFocus: isFocused && !store.isPaletteVisible && !store.isFindVisible
                && !store.isShortcutsVisible && store.peekTab == nil
                && store.renamingID == nil && store.spaceDraft == nil && preferences.hasOnboarded
        )
        .overlay(alignment: .top) {
            if let request = tab.permissionRequest {
                PermissionPrompt(tab: tab, request: request)
                    .id(request.id)
                    // Bölünmüş görünümdeki tutamağın altında kalsın.
                    .padding(.top, 28)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: tab.permissionRequest)
        .overlay(alignment: .topTrailing) {
            if let pending = tab.pendingPassword, tab.permissionRequest == nil,
               store.boostTabID != tab.id, !(isFocused && store.isFindVisible) {
                SavePasswordPrompt(tab: tab, pending: pending)
                    .id(pending.id)
                    .padding(.top, 14)
                    .padding(.trailing, 14)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .topTrailing)),
                                            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing))))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.84), value: tab.pendingPassword)
        .overlay {
            if let reader = tab.reader {
                ReaderView(tab: tab, content: reader)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: tab.reader)
        .overlay(alignment: .bottom) {
            if tab.reader == nil, let origin = ExtensionOrigin(pageURL: tab.displayURL) {
                ExtensionStoreBar(origin: origin, pageTitle: tab.title)
                    .id(origin)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: ExtensionOrigin(pageURL: tab.displayURL))
        .overlay(alignment: .topTrailing) {
            if store.boostTabID == tab.id {
                BoostPanel(tab: tab)
                    .padding(.top, isFocused && store.isFindVisible ? 56 : 12)
                    .padding([.horizontal, .bottom], 12)
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing))))
            }
        }
        .overlay {
            if assistant.agentTabID == tab.id {
                AgentGlow()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: assistant.agentTabID)
        .overlay(alignment: .topTrailing) {
            if isFocused && store.isFindVisible {
                FindBar()
                    .padding(10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if let session = store.captureSession, session.tab === tab {
                CaptureOverlay(session: session)
                    .id(session.id)
                    .transition(.opacity)
            }
        }
    }
}

private struct CardChrome: ViewModifier {
    let isFocused: Bool
    let showsFocus: Bool
    @EnvironmentObject private var store: BrowserStore

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        // Sayfanın kendisi SwiftUI ile kırpılmaz: web görünümü kendi katmanında köşeleri yuvarlatır (çok daha ucuz).
        // SwiftUI kırpması web içeriğinin her karesini maskeleyerek ekran dışında yeniden çizdirir.
        content
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(
                        showsFocus && isFocused ? store.theme.foreground.opacity(0.55) : .black.opacity(0.1),
                        lineWidth: showsFocus && isFocused ? 1.5 : 0.5
                    )
                    .animation(.easeOut(duration: 0.15), value: isFocused)
            )
            // Gölge sayfanın kendisine değil, arkasındaki sabit şekle verilir. Gölge doğrudan web içeriğine
            // uygulanırsa macOS onu sayfanın her karesinde yeniden hesaplar ve animasyonlu sayfalar yavaşlar.
            .background {
                shape
                    .fill(store.colorScheme == .dark ? Color(white: 0.1) : .white)
                    .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
            }
    }
}

extension View {
    func cardChrome(isFocused: Bool, showsFocus: Bool) -> some View {
        modifier(CardChrome(isFocused: isFocused, showsFocus: showsFocus))
    }
}

/// ⌘F ile açılan sayfada bul kutusu.
struct FindBar: View {
    @EnvironmentObject private var store: BrowserStore
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("", text: $store.findText)
                .placeholder("Find on page", isShown: store.findText.isEmpty)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .onSubmit { store.find() }
                .onKeyPress(.escape) { store.closeFind(); return .handled }
                .onChange(of: store.findText) { store.find() }
            if let label = store.findResult?.label {
                Text(label)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity)
            }
            FindButton(systemName: "chevron.up", help: "Previous (⇧⌘G)") { store.find(backwards: true) }
            FindButton(systemName: "chevron.down", help: "Next (⌘G)") { store.find() }
            FindButton(systemName: "xmark", help: "Close (Esc)") { store.closeFind() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(width: 330, height: 36)
        .glassCapsule()
        .animation(.easeOut(duration: 0.15), value: store.findResult)
        .onAppear { Task { @MainActor in isFocused = true } }
        .onChange(of: store.findFocusToken) { isFocused = true }
    }
}

private struct FindButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.secondary)
        .tooltip(help)
    }
}

// MARK: - Sekmeyi sürükleyip bölünmüş görünüm

extension UTType {
    /// Sekme sürüklemeleri için Mira'ya özel tür: web sayfası bunu metin sanıp içine yapıştırmaz.
    static let miraTab = UTType(exportedAs: "dev.mira.tab")
}

extension NSItemProvider {
    static func miraTab(_ id: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.miraTab.identifier, visibility: .ownProcess) { completion in
            completion(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }
}

/// Web alanının üstüne konan görünmez AppKit bırakma hedefi; imlecin olduğu yarıyı canlı olarak işaretler.
struct TabDropCatcher: NSViewRepresentable {
    let store: BrowserStore

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.store = store
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.store = store
    }

    final class CatcherView: NSView {
        weak var store: BrowserStore?

        override init(frame: NSRect) {
            super.init(frame: frame)
            registerForDraggedTypes([NSPasteboard.PasteboardType(UTType.miraTab.identifier)])
        }

        required init?(coder: NSCoder) { fatalError() }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { store?.splitDropSide = nil }
        }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            guard let store, let tab = store.draggingTab else { return false }
            store.dropTabIntoSplit(tab, side: side(for: sender))
            return true
        }

        private func side(for sender: NSDraggingInfo) -> SplitSide {
            convert(sender.draggingLocation, from: nil).x < bounds.midX ? .leading : .trailing
        }

        private func update(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard let store, store.canDropIntoSplit(store.draggingTab) else { return [] }
            let side = side(for: sender)
            if store.splitDropSide != side {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.splitDropSide = side }
            }
            return .move
        }
    }
}

/// Bırakmadan önce sonucu gösterir: sekme seçilen yarıda bir kart olarak, kalan sayfa diğer yarıda.
struct SplitDropPreview: View {
    let side: SplitSide
    @EnvironmentObject private var store: BrowserStore
    @Namespace private var zone

    var body: some View {
        let theme = store.theme
        GeometryReader { proxy in
            let gap: CGFloat = 8
            let half = (proxy.size.width - gap) / 2
            ZStack(alignment: .topLeading) {
                // Sayfanın üzeri hafifçe kararır; bırakma alanı öne çıkar.
                Rectangle()
                    .fill(.black.opacity(theme.isLight ? 0.12 : 0.28))

                HStack(spacing: gap) {
                    if side == .leading {
                        incoming.frame(width: half)
                        remaining.frame(width: half)
                    } else {
                        remaining.frame(width: half)
                        incoming.frame(width: half)
                    }
                }
                .padding(10)
            }
        }
        .allowsHitTesting(false)
    }

    /// Bırakılacak sekme: favicon, başlık ve hangi tarafa açılacağı.
    private var incoming: some View {
        let theme = store.theme
        return VStack(spacing: 10) {
            if let tab = store.draggingTab {
                FaviconView(tab: tab, size: 28)
                    .frame(width: 52, height: 52)
                    .background(theme.selectedFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(tab.title.isEmpty ? (tab.displayURL?.host() ?? "New Tab") : tab.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Label(side == .leading ? "Place on left" : "Place on right",
                  systemImage: side == .leading ? "rectangle.lefthalf.inset.filled" : "rectangle.righthalf.inset.filled")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryForeground)
        }
        .foregroundStyle(theme.foreground)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                ThemeBackground(theme: theme)
                Rectangle().fill(.white.opacity(theme.isLight ? 0.35 : 0.06))
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(theme.foreground.opacity(0.5), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .matchedGeometryEffect(id: "incoming", in: zone)
    }

    /// Diğer yarı: şu anki sayfa (ya da açık sekme sürükleniyorsa en son bakılan sekme) burada durur.
    private var remaining: some View {
        let partner = store.draggingTab.flatMap { store.splitPartner(for: $0) }
        return RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
            .strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                // Sürüklenen sekme şu anki sayfaysa, yanına hangi sayfanın geleceği yazılır.
                if let partner, store.draggingTabID == store.selectedID, store.activeSplit == nil {
                    VStack(spacing: 8) {
                        FaviconView(tab: partner, size: 22)
                        Text(partner.title.isEmpty ? (partner.displayURL?.host() ?? "Tab") : partner.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .transition(.opacity)
                }
            }
            .matchedGeometryEffect(id: "remaining", in: zone)
    }
}
