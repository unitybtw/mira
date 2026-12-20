import SwiftUI
import WebKit

/// Okuma modu: sayfanın üstüne açılan sade makale görünümü ve üstte yüzen ayar çubuğu.
struct ReaderView: View {
    @ObservedObject var tab: BrowserTab
    let content: ReaderContent
    @AppStorage("mira.reader.theme") private var theme = "auto"
    @AppStorage("mira.reader.size") private var fontSize = 19
    @AppStorage("mira.reader.serif") private var serif = true
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var showsSettings = false

    private var resolvedTheme: String {
        theme == "auto" ? (colorScheme == .dark ? "dark" : "light") : theme
    }

    var body: some View {
        ZStack(alignment: .top) {
            ReaderWebView(content: content, theme: resolvedTheme, fontSize: fontSize, serif: serif) { url in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { tab.reader = nil }
                tab.load(url)
            }
            toolbar
                .padding(.top, 14)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            Image(systemName: "doc.plaintext")
                .font(.system(size: 12, weight: .semibold))
                .padding(.leading, 12)
            Text("\(content.minutes) min read")
                .font(.system(size: 12, weight: .medium))
                .padding(.trailing, 4)
            Divider().frame(height: 16)
            ReaderToolbarButton(systemName: "textformat.size", help: "Text settings") { showsSettings.toggle() }
                .popover(isPresented: $showsSettings, arrowEdge: .bottom) { settings }
            ReaderToolbarButton(systemName: "xmark", help: "Exit reader mode (⇧⌘R)") {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { tab.reader = nil }
            }
            .padding(.trailing, 4)
        }
        .frame(height: 36)
        .glassCapsule()
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                SizeButton(label: "A", size: 12) { fontSize = max(14, fontSize - 1) }
                Text("\(fontSize)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                SizeButton(label: "A", size: 18) { fontSize = min(30, fontSize + 1) }
            }
            Picker("", selection: $serif) {
                Text("Serif").tag(true)
                Text("Sans serif").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 10) {
                ForEach([("auto", "Automatic"), ("light", "Light"), ("sepia", "Sepia"), ("gray", "Gray"), ("dark", "Dark")], id: \.0) { option in
                    ThemeSwatch(id: option.0, name: option.1, isSelected: theme == option.0) {
                        withAnimation(.snappy) { theme = option.0 }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 250)
        .animation(.snappy, value: fontSize)
    }
}

private struct ReaderToolbarButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 28)
                .background(Capsule().fill(.primary.opacity(isHovering ? 0.08 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .tooltip(help)
        .onHover { isHovering = $0 }
    }
}

private struct SizeButton: View {
    let label: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: size, weight: .medium, design: .serif))
                .frame(width: 44, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

private struct ThemeSwatch: View {
    let id: String
    let name: String
    let isSelected: Bool
    let action: () -> Void

    private var colors: (Color, Color) {
        switch id {
        case "light": (.white, Color(white: 0.12))
        case "sepia": (Color(red: 0.97, green: 0.945, blue: 0.89), Color(red: 0.3, green: 0.23, blue: 0.15))
        case "gray": (Color(white: 0.3), .white)
        case "dark": (Color(white: 0.11), Color(white: 0.9))
        default: (.white, .black)
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if id == "auto" {
                    Circle().fill(LinearGradient(colors: [.white, Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().fill(colors.0)
                }
                Text("A")
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundStyle(id == "auto" ? Color.gray : colors.1)
            }
            .frame(width: 32, height: 32)
            .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0).padding(-3))
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .tooltip(name)
    }
}

/// Makaleyi gösteren ayrı, kalıcı veri tutmayan web görünümü. Bağlantılar sekmede açılır.
private struct ReaderWebView: NSViewRepresentable {
    let content: ReaderContent
    let theme: String
    let fontSize: Int
    let serif: Bool
    let openLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.underPageBackgroundColor = .clear
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.openLink = openLink
        context.coordinator.loaded = content
        context.coordinator.applied = (theme, fontSize, serif)
        webView.loadHTMLString(ReaderMode.document(for: content, theme: theme, fontSize: fontSize, serif: serif), baseURL: content.url)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.openLink = openLink
        if coordinator.loaded != content {
            coordinator.loaded = content
            coordinator.applied = (theme, fontSize, serif)
            webView.loadHTMLString(ReaderMode.document(for: content, theme: theme, fontSize: fontSize, serif: serif), baseURL: content.url)
        } else if coordinator.applied != (theme, fontSize, serif) {
            coordinator.applied = (theme, fontSize, serif)
            webView.evaluateJavaScript(ReaderMode.settingsScript(theme: theme, fontSize: fontSize, serif: serif))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var openLink: ((URL) -> Void)?
        var loaded: ReaderContent?
        var applied: (String, Int, Bool) = ("", 0, false)

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                decisionHandler(.cancel)
                if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { openLink?(url) }
                return
            }
            // Gömülü videolar (iframe) yüklenebilir; ana çerçevede yalnızca kendi şablonumuz açılır.
            // Makaleden gelen bir <meta refresh> okuma görünümünü başka bir adrese götüremez.
            let isMain = action.targetFrame?.isMainFrame ?? true
            let isTemplate = action.request.url == loaded?.url || action.request.url?.absoluteString == "about:blank"
            decisionHandler(!isMain || (action.navigationType == .other && isTemplate) ? .allow : .cancel)
        }
    }
}
