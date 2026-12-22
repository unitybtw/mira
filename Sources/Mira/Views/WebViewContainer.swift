import SwiftUI
import WebKit

/// Seçili sekmenin WKWebView'ini gösterir; sekme değişince görünümü değiştirir.
/// Sekme o sırada Mira'nın yüzen PiP penceresindeyse WebView'i geri çekip çakıştırmaz,
/// bunun yerine akıcı bir Liquid Glass yer tutucu gösterir.
struct WebViewContainer: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var pip = PiPController.shared
    let theme: SpaceTheme
    let shouldFocus: Bool

    var body: some View {
        ZStack {
            if pip.isShowing(tab) {
                PiPTabPlaceholder(tab: tab, theme: theme)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                WebViewRepresentable(
                    webView: tab.webView,
                    // Hata ekranının altındaki sayfa tuşları almaz.
                    shouldFocus: shouldFocus && tab.failure == nil,
                    isOwnedByPiP: pip.isShowing(tab),
                    isReturningFromPiP: pip.isReturning(tab),
                    isCovered: tab.failure != nil
                )
                    .overlay {
                        if let failure = tab.failure {
                            PageFailureView(tab: tab, failure: failure)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: tab.failure == nil)
                    .overlay(alignment: .top) {
                        LoadingBar(progress: tab.progress, isLoading: tab.isLoading, theme: theme)
                            .padding(.horizontal, Theme.cardRadius * 0.6)
                    }
            }
        }
        .animation(BrowserStore.spring, value: pip.isShowing(tab))
    }
}

/// Video yüzen PiP penceresindeyken sekmenin içinde gösterilen sakin cam kart.
private struct PiPTabPlaceholder: View {
    @ObservedObject var tab: BrowserTab
    let theme: SpaceTheme

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            Rectangle().fill(theme.isLight ? Color.white.opacity(0.45) : Color.black.opacity(0.32))

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.16))
                        .frame(width: 60, height: 60)
                    Image(systemName: "pip.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                .glassBackground(cornerRadius: 30, tint: theme.accent.opacity(Theme.usesGlass ? 0.14 : 0))
                .frame(width: 60, height: 60)

                VStack(spacing: 4) {
                    Text("Playing in Picture in Picture")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                    Text(tab.media?.title ?? tab.title)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.foreground.opacity(0.68))
                        .lineLimit(1)
                        .frame(maxWidth: 360)
                }

                GlassActionButton(title: "Return Video Here", systemImage: "pip.exit", prominent: true, tint: theme.accent) {
                    PiPController.shared.close(tab: tab, pause: false)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .glassBackground(cornerRadius: 20, tint: theme.accent.opacity(Theme.usesGlass ? 0.06 : 0))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// Üstte, temanın renklerinde ince yükleme çizgisi; bitince yumuşakça kaybolur.
private struct LoadingBar: View {
    let progress: Double
    let isLoading: Bool
    let theme: SpaceTheme

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(LinearGradient(colors: theme.colors, startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * max(0.08, isLoading ? progress : 1), height: 2.5)
                .shadow(color: theme.accent.opacity(0.6), radius: 4)
                .animation(.easeOut(duration: 0.25), value: progress)
        }
        .frame(height: 2.5)
        .opacity(isLoading ? 1 : 0)
        .animation(.easeOut(duration: isLoading ? 0.1 : 0.5), value: isLoading)
        .allowsHitTesting(false)
    }
}

/// Kart genişlerken (panel ya da kenar çubuğu kapanırken) WebKit yeni açılan şeridi bir iki kare geç çiziyor;
/// o sırada görünen beyaz zemin yerine sayfanın kendi arka plan rengi kullanılır.
private final class PageContainer: NSView {
    private static let setBackground = NSSelectorFromString("_setBackgroundColor:")
    private var lastMatch = Date.distantPast

    override func setFrameSize(_ newSize: NSSize) {
        if newSize.width > frame.width || newSize.height > frame.height { matchPageBackground() }
        super.setFrameSize(newSize)
    }

    private func matchPageBackground() {
        // Animasyon boyunca her karede değil, hareketin başında bir kez.
        let now = Date()
        defer { lastMatch = now }
        guard now.timeIntervalSince(lastMatch) > 0.25,
              let webView = subviews.first as? WKWebView, webView.responds(to: Self.setBackground) else { return }
        // Renk yalnızca üzerine yazılan değer kaldırılınca okunabiliyor; okunur okunmaz geri konur.
        let override = webView.underPageBackgroundColor
        webView.underPageBackgroundColor = nil
        let pageColor = webView.underPageBackgroundColor
        webView.underPageBackgroundColor = override
        if let pageColor, pageColor.alphaComponent == 1 {
            webView.perform(Self.setBackground, with: pageColor)
        }
    }
}

private struct WebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView
    let shouldFocus: Bool
    let isOwnedByPiP: Bool
    let isReturningFromPiP: Bool
    let isCovered: Bool

    final class Coordinator {
        weak var lastWebView: WKWebView?
        var lastShouldFocus = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let container = PageContainer()
        container.wantsLayer = true
        container.layer?.cornerRadius = Theme.cardRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        if !isOwnedByPiP {
            attach(webView, to: container)
            if !isReturningFromPiP, webView.alphaValue < 1 { webView.alphaValue = 1 }
            context.coordinator.lastWebView = webView
        }
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        guard !isOwnedByPiP else { return }
        let didAttach = webView.superview !== container || context.coordinator.lastWebView !== webView
        if webView.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            attach(webView, to: container)
            if !isReturningFromPiP, webView.alphaValue < 1 {
                webView.alphaValue = 1
            }
        }
        let becameFocusable = shouldFocus && !context.coordinator.lastShouldFocus
        context.coordinator.lastWebView = webView
        context.coordinator.lastShouldFocus = shouldFocus

        if !shouldFocus, let responder = webView.window?.firstResponder as? NSView, isCovered, responder.isDescendant(of: webView) {
            webView.window?.makeFirstResponder(nil)
        }
        guard shouldFocus, (didAttach || becameFocusable) else { return }
        Task { @MainActor in
            guard let window = webView.window else { return }
            if let responder = window.firstResponder as? NSView {
                if responder.isDescendant(of: webView) { return }
                // Kenar çubuğu, AI paneli, adres çubuğu ya da metin kutusunda yazılırken odağı çalma.
                if responder is NSTextView || responder is NSTextField { return }
            }
            window.makeFirstResponder(webView)
        }
    }

    private func attach(_ webView: WKWebView, to container: NSView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
