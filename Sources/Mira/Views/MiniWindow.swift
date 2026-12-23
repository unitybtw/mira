import AppKit
import SwiftUI

/// Arc'taki "Little Arc" gibi: başka uygulamalardan gelen bağlantılar küçük, hızlı bir pencerede açılır.
/// Sayfa beğenilirse tek tıkla ana pencereye sekme olarak taşınır.
@MainActor
final class MiniWindows: NSObject, NSWindowDelegate {
    static let shared = MiniWindows()

    private var windows: [NSWindow: BrowserTab] = [:]

    func open(_ url: URL, store: BrowserStore) {
        let tab = BrowserTab(url: url, spaceID: store.currentSpaceID, store: store)
        present(tab, title: url.host() ?? "Mira", store: store)
    }

    /// Gizli pencere: kendine ait, diske hiçbir şey yazmayan bir veri deposu kullanır.
    /// Pencere kapanınca çerezler ve site verileri yok olur, geçmişe kayıt düşmez.
    func openPrivate(_ url: URL? = nil, store: BrowserStore) {
        let configuration = BrowserTab.makeConfiguration(dataStore: .nonPersistent())
        let tab = BrowserTab(url: nil, spaceID: store.currentSpaceID, configuration: configuration, store: store)
        tab.isPrivate = true
        ContentBlocker.shared.apply(to: tab.webView)
        if let url { tab.load(url) }
        present(tab, title: "Private Window", store: store)
    }

    private func present(_ tab: BrowserTab, title: String, store: BrowserStore) {
        tab.isMini = true

        let size = NSSize(width: 860, height: 680)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("MiraMini")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = title
        window.isReleasedWhenClosed = false
        // Boş "unified" araç çubuğu trafik ışıklarını üst çubuğun ortasına indirir.
        let toolbar = NSToolbar(identifier: "MiraMini")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.animationBehavior = .documentWindow
        window.minSize = NSSize(width: 480, height: 360)
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: MiniBrowserView(tab: tab) { [weak self, weak window] in
                guard let self, let window else { return }
                self.moveToMainWindow(window, store: store)
            } close: { [weak window] in
                window?.performClose(nil)
            }
            .environmentObject(store)
        )
        place(window, size: size)
        windows[window] = tab
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// ⌘W mini pencerede o pencereyi kapatır; mini pencere öndeyse true döner.
    func closeKeyWindow() -> Bool {
        guard let window = NSApp.keyWindow, windows[window] != nil else { return false }
        window.performClose(nil)
        return true
    }

    /// Bu web görünümünü taşıyan mini pencere sekmesi.
    func tab(containing webView: AnyObject) -> BrowserTab? {
        windows.values.first { $0.webView === webView }
    }

    /// Ön plandaki mini penceredeki sekme (yazdırma gibi komutlar için).
    var keyTab: BrowserTab? {
        NSApp.keyWindow.flatMap { windows[$0] }
    }

    private func moveToMainWindow(_ window: NSWindow, store: BrowserStore) {
        guard windows[window]?.isPrivate == false, let tab = windows.removeValue(forKey: window) else { return }
        if store.miniFindTab === tab { store.closeFind() }
        // Web görünümü önce mini pencereden ayrılır, sonra ana penceredeki sekmeye geçer.
        window.delegate = nil
        window.orderOut(nil)
        window.contentView = nil
        tab.isMini = false
        store.adoptTab(tab)
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" }) {
            main.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let tab = windows.removeValue(forKey: window) else { return }
        window.delegate = nil
        if let store = tab.store, store.miniFindTab === tab { store.closeFind() }
        tab.tearDown()
        // Sayfanın sesi pencere kapandıktan sonra çalmaya devam etmesin.
        DispatchQueue.main.async { window.contentView = nil }
    }

    /// Açık bir mini pencere varsa yenisi biraz kaydırılarak, yoksa farenin olduğu ekranın ortasına yerleşir.
    private func place(_ window: NSWindow, size: NSSize) {
        if let last = windows.keys.max(by: { $0.windowNumber < $1.windowNumber }), last.isVisible {
            window.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 28, y: last.frame.maxY - 28))
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { window.center(); return }
        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + visible.height * 0.04)
        window.setFrameOrigin(origin)
    }
}

/// Mini pencerenin içeriği: üstte site adı ve düğmeler, altta camdan çerçeve içinde sayfa.
struct MiniBrowserView: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var downloads = DownloadManager.shared
    let moveToMain: () -> Void
    let close: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var address = ""
    @FocusState private var addressFocused: Bool

    /// Gizli pencere her zaman koyu mor tonda görünür; normal pencereyle karışmasın.
    var body: some View {
        ZStack {
            if tab.isPrivate {
                LinearGradient(colors: [Color(red: 0.16, green: 0.1, blue: 0.26), Color(red: 0.09, green: 0.07, blue: 0.15)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                ThemeBackground(theme: store.theme)
            }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    // Trafik ışıklarına yer.
                    Color.clear.frame(width: 70, height: 1)
                    MiniButton(systemName: "chevron.left", help: "Back") { tab.goBack() }
                        .overlay { HistoryStepsMenu(tab: tab, back: true, isEnabled: tab.canStepBack) }
                        .disabled(!tab.canStepBack)
                        .opacity(tab.canStepBack ? 1 : 0.35)
                    if tab.isPrivate {
                        privateAddressBar
                    } else {
                    FaviconView(tab: tab, size: 14)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(tab.title.isEmpty ? "Loading…" : tab.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(SiteIdentity.display(tab.displayURL) ?? "")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    Spacer(minLength: 12)
                    MiniButton(systemName: "link", help: "Copy link") { store.copyLink(of: tab) }
                    // Gizli pencere ana pencereye taşınamaz: taşınsaydı adresi oturuma ve arşive yazılırdı (Chrome da izin vermez).
                    if !tab.isPrivate {
                        GlassActionButton(title: "Open in Mira", systemImage: "arrow.up.right.square", action: moveToMain)
                        .tooltip("Move to main window as a tab (⌘O)")
                        .keyboardShortcut("o", modifiers: .command)
                    }
                    }
                }
                .foregroundStyle(tab.isPrivate ? Color.white : store.theme.foreground)
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .frame(height: 52)

                WebViewContainer(tab: tab, theme: store.theme, shouldFocus: !addressFocused && store.miniFindTab !== tab && !(tab.isPrivate && tab.displayURL == nil))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .strokeBorder(.black.opacity(0.08), lineWidth: 0.5)
                    )
                    .overlay(alignment: .top) {
                        if let request = tab.permissionRequest {
                            PermissionPrompt(tab: tab, request: request)
                                .id(request.id)
                                .padding(.top, 14)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.38, dampingFraction: 0.82), value: tab.permissionRequest)
                    .overlay(alignment: .topTrailing) {
                        if store.miniFindTab === tab {
                            FindBar()
                                .padding(10)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        } else if let pending = tab.pendingPassword, tab.permissionRequest == nil {
                            SavePasswordPrompt(tab: tab, pending: pending)
                                .id(pending.id)
                                .padding(12)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.84), value: tab.pendingPassword)
                    .overlay {
                        if let session = store.captureSession, session.tab === tab {
                            CaptureOverlay(session: session)
                                .id(session.id)
                                .transition(.opacity)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if let notice = downloads.privateNotice, notice.webView === tab.webView {
                            ToastView(toast: notice.toast)
                                .id(notice.toast.id)
                                .padding(.bottom, 22)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    .padding([.horizontal, .bottom], Theme.cardInset)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, tab.isPrivate ? .dark : store.colorScheme)
        .onAppear {
            address = tab.displayURL?.absoluteString ?? ""
            if tab.isPrivate && tab.displayURL == nil { addressFocused = true }
        }
        .onChange(of: tab.addressFocusToken) {
            addressFocused = true
            Task { @MainActor in NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil) }
        }
        .onChange(of: tab.displayURL) { if !addressFocused { address = tab.displayURL?.absoluteString ?? "" } }
    }

    /// Gizli pencerenin adres çubuğu: yazılan adrese gider ya da arama yapar.
    private var privateAddressBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "eyeglasses")
                    .font(.system(size: 11, weight: .bold))
                Text("Private")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Color.purple.opacity(0.55), in: Capsule())
            .tooltip("No history is kept; cookies and website data are deleted when the window closes.")

            HStack(spacing: 6) {
                if tab.displayURL != nil, !addressFocused {
                    FaviconView(tab: tab, size: 13)
                }
                TextField("", text: $address)
                    .placeholder("Search privately or enter address", isShown: address.isEmpty)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($addressFocused)
                    .onSubmit {
                        let text = address.trimmingCharacters(in: .whitespaces)
                        guard !text.isEmpty else { return }
                        tab.load(URLInput.url(from: text))
                        addressFocused = false
                    }
                if tab.isLoading {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.white.opacity(addressFocused ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .animation(.easeOut(duration: 0.15), value: addressFocused)

            MiniButton(systemName: "arrow.clockwise", help: "Reload") { tab.reload() }
        }
    }
}

private struct MiniButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .tooltip(help)
    }
}
