import AppKit
import SwiftUI

enum Theme {
    static let sidebarWidth: CGFloat = 248
    static let sidebarMinWidth: CGFloat = 200
    static let sidebarMaxWidth: CGFloat = 400
    /// macOS'un pencere köşe yarıçapı (macOS 26'da 16, öncesinde 10).
    static var windowRadius: CGFloat { usesGlass ? 16 : 10 }
    /// Apple'ın eş merkezli köşe kuralı: pencere kenarından `inset` kadar içerideki yüzeyin yarıçapı
    /// pencereninkinden o kadar küçük olur; böylece köşelerdeki boşluk her yerde aynı kalır.
    static func concentric(_ inset: CGFloat) -> CGFloat { max(4, windowRadius - inset) }
    static var cardRadius: CGFloat { usesGlass ? concentric(cardInset) : 10 }
    static let rowRadius: CGFloat = 8
    /// Mira AI'ın renkleri logodan gelir: gül (beyaz yazı için yeterince koyu), şeftali ve gece moru.
    /// AI'a ait her şey bu üç renkle çizilir; hazır mor-mavi geçişler ve gökkuşağı kullanılmaz.
    static let miraRose = Color(red: 0.84, green: 0.22, blue: 0.43)
    static let miraPeach = Color(red: 1, green: 0.61, blue: 0.47)
    static let miraViolet = Color(red: 0.48, green: 0.21, blue: 0.82)
    static var cardInset: CGFloat { usesGlass ? 6 : 8 }
    static let topBarHeight: CGFloat = 28
    /// Yüzen kenar çubuğunun pencere kenarından boşluğu.
    static let floatingInset: CGFloat = 6
}

// MARK: - Alan arka planı

/// Alanın renk geçişi + Arc'taki gibi hafif "grain" dokusu. Tema değişince yumuşakça geçiş yapar.
struct ThemeBackground: View {
    let theme: SpaceTheme

    var body: some View {
        ZStack {
            theme.gradient
                .id(theme.id)
                .transition(.opacity)
            GrainOverlay()
        }
        .animation(.easeInOut(duration: 0.45), value: theme.id)
    }
}

struct GrainOverlay: View {
    var body: some View {
        Rectangle()
            .fill(ImagePaint(image: Image(nsImage: Grain.image), scale: 0.5))
            .opacity(0.05)
            .blendMode(.overlay)
            .allowsHitTesting(false)
    }
}

private enum Grain {
    static let image: NSImage = {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size)
        for index in pixels.indices { pixels[index] = UInt8.random(in: 0...255) }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cgImage = CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return NSImage() }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }()
}

// MARK: - Düğmeler

/// Basınca hafifçe küçülen, üzerine gelince arka planı beliren ikon düğmesi.
struct IconButton: View {
    let systemName: String
    var help: String = ""
    var size: CGFloat = 28
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .regular))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(store.theme.foreground.opacity(0.78))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(help)
    }
}

struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Liquid Glass düğmeler

/// Apple'ın yeni (macOS 26) cam düğmesi: `prominent` vurgulu ana eylem, diğeri sade cam.
/// Eski macOS'te aynı ölçülerde kapsül düğmeye döner.
struct GlassActionButton: View {
    let title: String
    var systemImage: String? = nil
    var prominent = false
    var role: ButtonRole? = nil
    var tint: Color? = nil
    var fullWidth = false
    var shortcut: String? = nil
    let action: () -> Void

    var body: some View {
        let label = HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
            if let shortcut {
                Text(shortcut).opacity(0.55).font(.system(size: 11, weight: .medium))
            }
        }
        .font(.system(size: 12.5, weight: .semibold))
        .padding(.horizontal, 4)
        .frame(maxWidth: fullWidth ? .infinity : nil)

        if #available(macOS 26.0, *) {
            if prominent {
                Button(role: role, action: action) { label }
                    .buttonStyle(.glassProminent)
                    .tint(tint ?? (role == .destructive ? .red : .accentColor))
                    .controlSize(.large)
            } else {
                Button(role: role, action: action) { label }
                    .buttonStyle(.glass)
                    .tint(tint)
                    .controlSize(.large)
            }
        } else {
            let accent = tint ?? (role == .destructive ? .red : .accentColor)
            Button(role: role, action: action) {
                label
                    .foregroundStyle(prominent ? Color.white : (role == .destructive ? Color.red : Color.primary))
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(
                        Capsule().fill(prominent ? AnyShapeStyle(accent.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle(scale: 0.96))
        }
    }
}

/// Simgeli yuvarlak cam düğme (oynatıcı, araç çubuğu).
struct GlassIconButton: View {
    let systemName: String
    var help: String = ""
    var size: CGFloat = 30
    let action: () -> Void

    var body: some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                Image(systemName: systemName)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .frame(width: size * 0.62, height: size * 0.62)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tooltip(help)
        } else {
            Button(action: action) {
                Image(systemName: systemName)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(.regularMaterial, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .tooltip(help)
        }
    }
}

// MARK: - Pencere erişimi

/// SwiftUI penceresinin NSWindow'una erişip trafik ışıklarını gösterip gizler.
struct WindowAccessor: NSViewRepresentable {
    let trafficLightsVisible: Bool
    let onTitlebarChange: (TitlebarMetrics) -> Void

    @MainActor
    final class Coordinator {
        var trafficLightsVisible = true
        var onTitlebarChange: (TitlebarMetrics) -> Void = { _ in }
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        @MainActor
        func configure(_ window: NSWindow?) {
            guard let window else { return }
            if window.identifier?.rawValue != "MiraMain" {
                window.identifier = NSUserInterfaceItemIdentifier("MiraMain")
                window.animationBehavior = .documentWindow
            }
            if observedWindow !== window {
                observers.forEach(NotificationCenter.default.removeObserver)
                observers.removeAll()
                observedWindow = window
                let center = NotificationCenter.default
                observers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        window?.toolbar = nil
                        self?.onTitlebarChange(TitlebarMetrics(centerY: 18, trailing: 0, isFullScreen: true))
                    }
                })
                observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated { self?.configure(window) }
                })
            }
            let isFullScreen = window.styleMask.contains(.fullScreen)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            if Theme.usesGlass, window.toolbar == nil, !isFullScreen {
                let toolbar = NSToolbar(identifier: "MiraWindow")
                toolbar.displayMode = .iconOnly
                window.toolbar = toolbar
                window.toolbarStyle = .unified
            }
            let alpha: CGFloat = trafficLightsVisible ? 1 : 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    window.standardWindowButton(kind)?.animator().alphaValue = alpha
                }
            }
            reportTitlebar(of: window)
        }

        @MainActor
        private func reportTitlebar(of window: NSWindow) {
            if window.styleMask.contains(.fullScreen) {
                let metrics = TitlebarMetrics(centerY: 18, trailing: 0, isFullScreen: true)
                Task { @MainActor in onTitlebarChange(metrics) }
                return
            }
            guard let close = window.standardWindowButton(.closeButton),
                  let zoom = window.standardWindowButton(.zoomButton),
                  let content = window.contentView else { return }
            let closeFrame = close.convert(close.bounds, to: content)
            let zoomFrame = zoom.convert(zoom.bounds, to: content)
            let centerY = content.isFlipped ? closeFrame.midY : content.bounds.height - closeFrame.midY
            let metrics = TitlebarMetrics(centerY: centerY.rounded(), trailing: zoomFrame.maxX.rounded())
            Task { @MainActor in onTitlebarChange(metrics) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = WindowObservingView()
        let coordinator = context.coordinator
        coordinator.trafficLightsVisible = trafficLightsVisible
        coordinator.onTitlebarChange = onTitlebarChange
        view.onWindow = { window in coordinator.configure(window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.trafficLightsVisible = trafficLightsVisible
        coordinator.onTitlebarChange = onTitlebarChange
        coordinator.configure(view.window)
    }
}

/// Pencereye eklendiği anda (pencere henüz gösterilmeden) haber verir.
final class WindowObservingView: NSView {
    var onWindow: ((NSWindow) -> Void)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let newWindow { onWindow?(newWindow) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { onWindow?(window) }
    }
}

// MARK: - Liquid Glass

extension Theme {
    /// macOS 26 ve sonrasında Apple'ın Liquid Glass malzemesi kullanılır; öncesinde eski görünüm kalır.
    static var usesGlass: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }

    /// Kenar çubuğu ayrı bir cam panel mi (Ayarlar > Görünüm)? Varsayılan Arc: pencereyle bütün.
    @MainActor static var sidebarIsGlass: Bool { usesGlass && Preferences.shared.sidebarStyle == .glass }
    /// Kenar çubuğu camdan bir panel olarak pencere kenarlarından bu kadar içeride durur.
    @MainActor static var panelInset: CGFloat { sidebarIsGlass ? 6 : 0 }
    /// Kenar çubuğu paneli kartla aynı boşlukta durur, bu yüzden aynı eş merkezli yarıçapı alır.
    @MainActor static var panelRadius: CGFloat { sidebarIsGlass ? concentric(panelInset) : 8 }
}

extension View {
    /// Yüzen paneller için cam zemin (komut çubuğu, bul kutusu, Peek…).
    @ViewBuilder
    func glassBackground(cornerRadius: CGFloat, tint: Color? = nil, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            modifier(DarkGlassBacking(shape: shape))
                .glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        }
    }

    /// Hap biçimli cam (bildirimler, düğme grupları).
    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            modifier(DarkGlassBacking(shape: Capsule(), isOn: tint == nil))
                .glassEffect(.regular.tint(tint).interactive(interactive), in: Capsule())
        } else {
            background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

/// Koyu görünümde cam beyaz bir sayfanın üstündeyken griye açılıyor ve beyaz yazı okunmuyordu;
/// yazının arkasına hafif bir karartma koyar. Açık görünümde hiçbir şey değişmez.
private struct DarkGlassBacking<S: Shape>: ViewModifier {
    let shape: S
    var isOn = true
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background(shape.fill(.black.opacity(isOn && scheme == .dark ? 0.38 : 0)))
    }
}

/// Yakın cam öğelerin Liquid Glass'ta birbirine akarak birleşmesini sağlar.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// Kenar çubuğunun cam paneli: alanın renkleri camın arkasından süzülür.
struct SidebarGlassPanel: ViewModifier {
    @ObservedObject private var preferences = Preferences.shared
    let theme: SpaceTheme
    var isFloating = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        if #available(macOS 26.0, *), Theme.sidebarIsGlass || isFloating {
            content
                .glassEffect(.regular.tint(theme.accent.opacity(theme.isLight ? 0.12 : 0.28)), in: shape)
                .shadow(color: .black.opacity(isFloating ? 0.18 : 0), radius: 20, x: 4)
        } else if isFloating {
            content
                .background { ThemeBackground(theme: theme).clipShape(shape) }
                .overlay(shape.strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 18, x: 4)
        } else {
            content
        }
    }
}

extension View {
    /// İpucu ve erişilebilirlik adı birlikte: simgeli düğmeler VoiceOver'da SF Symbol adıyla
    /// ("Books Standing Vertically On A Shelf") değil, ne yaptıklarıyla okunur.
    func tooltip(_ text: String) -> some View {
        modifier(TooltipModifier(text: text))
    }
}

extension View {
    /// Düz metin alanlarının ipucu yazısı. Cam yüzeydeki alanlarda sistem kendi ipucunu soluklaştırmıyor;
    /// yazılmış gerçek metinden ayırt edilemiyordu. Alanın hemen ardına eklenir ki yazı tipi ikisine de uygulansın.
    func placeholder(_ text: String, isShown: Bool) -> some View {
        overlay(alignment: .topLeading) {
            if isShown {
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(text)
    }
}

private struct TooltipModifier: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        // Boş ipucu, öğenin kendi adını (ör. sekme başlığını) silmesin.
        if text.isEmpty {
            content
        } else {
            content.help(text).accessibilityLabel(text)
        }
    }
}
