import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var preferences = Preferences.shared
    @ObservedObject private var assistant = AIPresence.shared
    @ObservedObject private var sidePanels = WebPanels.shared
    @ViewState private var isPeekingSidebar = false
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack(alignment: .topLeading) {
            ThemeBackground(theme: store.theme)

            HStack(spacing: 0) {
                if store.isSidebarVisible {
                    SidebarView()
                        .modifier(SidebarGlassPanel(theme: store.theme))
                        .padding([.leading, .vertical], Theme.panelInset)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                WebCard()
                    .overlay {
                        if let peek = store.peekTab {
                            PeekView(tab: peek)
                                .transition(.opacity)
                                .zIndex(1)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let toast = store.toast {
                            ToastView(toast: toast)
                                .id(toast.id)
                                .padding(.bottom, 22)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, Theme.cardInset)
                    .padding(.trailing, Theme.cardInset)
                    .padding(.leading, store.isSidebarVisible ? Theme.panelInset : Theme.cardInset)
                // Sağda tek yuva var: Mira AI ile paneller arasında geçerken yuva yerinde kalır, yalnızca içi değişir.
                // Ayrı ayrı girip çıkarken aralarında boşluk açılıyordu.
                if assistant.isVisible || sidePanels.isVisible {
                    ZStack {
                        if assistant.isVisible {
                            AIPanel().transition(.opacity)
                        } else {
                            SidePanelView().transition(.opacity)
                        }
                    }
                    .frame(width: rightPanelWidth)
                    // İçerik değişirken panel saydamlaşmasın; kayarken de içi panelle tek parça hareket etsin.
                    .background(store.theme.isLight ? Color(white: 0.985) : Color(white: 0.12),
                                in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    .geometryGroup()
                    .padding(.vertical, Theme.cardInset)
                    .padding(.trailing, Theme.cardInset)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(BrowserStore.spring, value: preferences.sidebarStyle)
            .animation(BrowserStore.spring, value: sidePanels.activePanel?.isMobile)

            if !store.isSidebarVisible {
                peekLayer
            }

            tabPreviewLayer
                .zIndex(8)

            // Kenar çubuğundan tutulan sekme: içeride satırının yerinde, dışarıda imlecin yanında taşınır.
            SidebarDragGhost()
                .zIndex(16)

            if store.isSwitcherPresented {
                TabSwitcher()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(20)
            }

            if store.isShortcutsVisible {
                Color.black.opacity(0.18)
                    .contentShape(Rectangle())
                    .onTapGesture { store.toggleShortcuts() }
                    .transition(.opacity)
                    .zIndex(18)
                ShortcutsSheet()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    .zIndex(19)
            }

            if store.isPaletteVisible {
                Color.black.opacity(0.08)
                    .contentShape(Rectangle())
                    .onTapGesture { store.hidePalette() }
                    .transition(.opacity)
                    .zIndex(9)
                paletteLayer
                    .zIndex(10)
            }
        }
        // İlk açılışta karşılama ve kurulum akışı her şeyin üstünde.
        .overlay {
            if !preferences.hasOnboarded {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .coordinateSpace(.named("mira.window"))
        .ignoresSafeArea()
        .background(WindowAccessor(trafficLightsVisible: store.isSidebarVisible || isPeekingSidebar) { metrics in
            store.updateTitlebar(metrics)
        })
        .onAppear {
            SettingsOpener.shared.openAction = openWindow
            Preferences.shared.applyAppearance()
            store.colorScheme = systemScheme
            store.installEventMonitors()
            store.hasLaunched = true
        }
        .onChange(of: systemScheme) {
            withAnimation(.easeInOut(duration: 0.4)) { store.colorScheme = systemScheme }
            Preferences.shared.syncAppIcon()
        }
        .onChange(of: store.isSidebarVisible) { isPeekingSidebar = false }
    }

    private var rightPanelWidth: CGFloat {
        if assistant.isVisible { return 372 }
        return sidePanels.activePanel?.isMobile == false ? 460 : 390
    }

    /// Kenar çubuğunda bir sekmenin üzerinde beklenince yanında beliren önizleme kartı.
    private var tabPreviewLayer: some View {
        GeometryReader { proxy in
            if let hover = store.tabHover, store.isSidebarVisible, !store.isLibraryVisible,
               let tab = store.tabs.first(where: { $0.id == hover.tabID }) {
                TabPreviewCard(tab: tab)
                    .offset(x: store.sidebarWidth + Theme.panelInset + 10,
                            y: min(max(10, hover.midY - 46), proxy.size.height - TabPreviewCard.height - 10))
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .leading)))
            }
        }
        .allowsHitTesting(false)
    }

    /// ⌘L Arc'taki gibi adres alanının üstünde açılır; yeni sekme ise ortada.
    @ViewBuilder
    private var paletteLayer: some View {
        let anchoredToSidebar = store.paletteEditsCurrentTab && store.isSidebarVisible
        GeometryReader { proxy in
            if anchoredToSidebar {
                let top = max(0, store.titlebar.centerY - Theme.topBarHeight / 2) + Theme.topBarHeight + 6
                CommandPalette(session: store.paletteSession, maxListHeight: paletteListHeight(below: top, in: proxy.size))
                    .padding(.leading, Theme.panelInset + 6)
                    .padding(.trailing, 24)
                    .padding(.top, top)
            } else {
                // Kenar çubuğu açıkken sayfa alanının ortasında durur, kenar çubuğunun üstüne taşmaz.
                let leading = store.isSidebarVisible && proxy.size.width - store.sidebarWidth > 700 ? store.sidebarWidth : 0
                let top = max(60, proxy.size.height * 0.16)
                CommandPalette(session: store.paletteSession, maxListHeight: paletteListHeight(below: top, in: proxy.size))
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, leading)
                    .padding(.top, top)
            }
        }
        // Her açılış ayrı bir çubuktur; kapanmakta olan eskisi solarken yenisi boş gelir.
        .id(store.paletteSession)
        .transition(anchoredToSidebar ? .scale(scale: 0.97, anchor: .topLeading).combined(with: .opacity) : .paletteMorph)
    }

    /// Liste küçük pencerede alttan taşmaz.
    private func paletteListHeight(below top: CGFloat, in size: CGSize) -> CGFloat {
        min(452, max(140, size.height - top - 52 - 28))
    }

    /// Kenar çubuğu gizliyken fare sol kenara gelince yüzen kenar çubuğu açılır.
    @ViewBuilder
    private var peekLayer: some View {
        if isPeekingSidebar {
            SidebarView(isFloating: true)
                .modifier(SidebarGlassPanel(theme: store.theme, isFloating: true))
                .padding(Theme.floatingInset)
                .onHover { hovering in
                    guard !hovering else { return }
                    // Popover, bağlam menüsü, sekme sürükleme ya da yeniden adlandırma açıkken kenar çubuğu kapanmasın.
                    let hasChildPopover = NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" })?
                        .childWindows?.contains(where: { $0.isVisible }) ?? false
                    guard !hasChildPopover, !store.isSharePresented, !SidebarDrag.shared.isActive,
                          store.renamingID == nil, store.spaceDraft == nil else { return }
                    withAnimation(BrowserStore.spring) { isPeekingSidebar = false }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
                .zIndex(5)
        } else {
            Color.clear
                .frame(width: 10)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering { withAnimation(BrowserStore.spring) { isPeekingSidebar = true } }
                }
                .zIndex(5)
        }
    }
}

/// Arc'taki Peek: bağlantı, sayfanın üstünde yüzen bir kartta açılır.
private struct PeekView: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        ZStack {
            Color.black.opacity(0.22)
                .contentShape(Rectangle())
                .onTapGesture { store.closePeek() }

            VStack(spacing: Theme.usesGlass ? 2 : 0) {
                HStack(spacing: 8) {
                    FaviconView(tab: tab, size: 14)
                    Text(SiteIdentity.display(tab.displayURL) ?? tab.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer()
                    PeekButton(systemName: "arrow.up.left.and.arrow.down.right", help: "Open as tab") { store.expandPeek() }
                    PeekButton(systemName: "xmark", help: "Close (Esc)") { store.closePeek() }
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .frame(height: 38)
                .background { if !Theme.usesGlass { Rectangle().fill(.bar) } }

                WebViewContainer(tab: tab, theme: store.theme, shouldFocus: !store.isPaletteVisible)
                    .overlay(alignment: .top) {
                        if let request = tab.permissionRequest {
                            PermissionPrompt(tab: tab, request: request)
                                .id(request.id)
                                .padding(.top, 14)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.38, dampingFraction: 0.82), value: tab.permissionRequest)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.usesGlass ? 12 : 0, style: .continuous))
                    .padding([.horizontal, .bottom], Theme.usesGlass ? 6 : 0)
            }
            .modifier(PeekFrame())
            .padding(.horizontal, 48)
            .padding(.vertical, 36)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
    }
}

/// macOS 26'da sayfa cam bir çerçevenin içinde yüzer; öncesinde düz kart.
private struct PeekFrame: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .background { shape.fill(.black.opacity(0.001)).shadow(color: .black.opacity(0.25), radius: 30, y: 12) }
        } else {
            content
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(colorScheme == .dark ? Color(white: 0.12) : .white)
                        .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
                }
        }
    }
}

private struct PeekButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(isHovered ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.secondary)
        .onHover { isHovered = $0 }
        .tooltip(help)
    }
}

/// Alttan kısa süreliğine beliren bildirim (bağlantı kopyalandı, indirildi…).
struct ToastView: View {
    @EnvironmentObject private var store: BrowserStore
    let toast: Toast
    @ViewState private var isActionHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: toast.icon)
                .font(.system(size: 11.5, weight: .medium))
            Text(toast.message)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
            if let action = toast.action {
                Button { store.perform(action) } label: {
                    Text(action.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 11)
                        .frame(height: 24)
                        .background(.white.opacity(isActionHovered ? 0.3 : 0.18), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isActionHovered = hovering } }
                .padding(.leading, 5)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 16)
        .padding(.trailing, toast.action == nil ? 16 : 5)
        .frame(height: 34)
        // Beyaz sayfanın üstünde de okunsun: cam tek başına fazla açılıyor.
        .background(.black.opacity(0.45), in: Capsule())
        .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.55 : 0))
        .environment(\.colorScheme, .dark)
        .onHover { if toast.action != nil { store.holdToast($0) } }
        .frame(maxWidth: 420)
        .allowsHitTesting(toast.action != nil)
    }
}

/// Açık sekme yokken: alanın renk tonunu taşıyan sade boş yüzey.
struct EmptyCard: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let theme = store.theme
        ZStack {
            ThemeBackground(theme: theme)
            Rectangle().fill(theme.isLight ? Color.white.opacity(0.42) : Color.white.opacity(0.045))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
