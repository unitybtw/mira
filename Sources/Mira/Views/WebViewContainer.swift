import SwiftUI
import WebKit

/// Seçili sekmenin WKWebView'ini gösterir; sekme değişince görünümü değiştirir.
struct WebViewContainer: View {
    @ObservedObject var tab: BrowserTab
    let theme: SpaceTheme
    let shouldFocus: Bool

    var body: some View {
        WebViewRepresentable(webView: tab.webView, shouldFocus: shouldFocus)
            .overlay(alignment: .top) {
                LoadingBar(progress: tab.progress, isLoading: tab.isLoading, theme: theme)
                    .padding(.horizontal, Theme.cardRadius * 0.6)
            }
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

private struct WebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView
    let shouldFocus: Bool

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = Theme.cardRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        attach(webView, to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if webView.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            attach(webView, to: container)
            // Sekme değişiminde kısa bir yumuşak geçiş.
            webView.alphaValue = 0.6
            NSAnimationContext.runAnimationGroup { animation in
                animation.duration = 0.18
                webView.animator().alphaValue = 1
            }
        }
        guard shouldFocus else { return }
        Task { @MainActor in
            guard let window = webView.window else { return }
            if let responder = window.firstResponder as? NSView, responder.isDescendant(of: webView) { return }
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
