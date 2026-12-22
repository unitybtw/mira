import SwiftUI
import WebKit

/// Sağ kenardaki panel: üstte panel simgeleri, altında seçili site ya da alanın notları.
struct SidePanelView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var panels = WebPanels.shared
    @Namespace private var selection

    var body: some View {
        let theme = store.theme
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        VStack(spacing: 0) {
            strip
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 8)

            Divider().opacity(0.5)

            ZStack {
                if panels.isAdding {
                    AddPanelView()
                        .transition(.opacity.combined(with: .offset(y: 8)))
                } else if let panel = panels.activePanel {
                    WebPanelContent(panel: panel)
                        .id(panel.id)
                        .transition(.opacity)
                } else {
                    NotesView()
                        .id(store.currentSpaceID)
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.easeOut(duration: 0.18), value: panels.activeID)
            .animation(.easeOut(duration: 0.18), value: panels.isAdding)
        }
        .environment(\.colorScheme, theme.isLight ? .light : .dark)
        .background(theme.isLight ? Color(white: 0.985) : Color(white: 0.12))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black.opacity(theme.isLight ? 0.08 : 0.3), lineWidth: 0.5))
        .shadow(color: .black.opacity(theme.isLight ? 0.06 : 0.2), radius: 8, y: 2)
    }

    private var strip: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    StripButton(isSelected: panels.activeID == WebPanels.notesID && !panels.isAdding, selection: selection, help: "Notes") {
                        Image(systemName: "note.text")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.orange)
                    } action: { panels.show(WebPanels.notesID) }

                    ForEach(panels.panels) { panel in
                        StripButton(isSelected: panels.activeID == panel.id && !panels.isAdding, selection: selection, help: panel.title) {
                            PanelIcon(url: panel.url, name: panel.title, size: 18)
                        } action: { panels.show(panel.id) }
                        .contextMenu {
                            Button("Reload") { panels.reload(panel) }
                            Button("Open in Tab") { panels.openInTab(panel) }
                            Toggle("Phone Layout", isOn: Binding(get: { panel.isMobile }, set: { panels.setMobile($0, for: panel) }))
                            Divider()
                            Button("Remove Panel") { panels.remove(panel) }
                        }
                    }

                    StripButton(isSelected: panels.isAdding, selection: selection, help: "Add panel") {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                    } action: { withAnimation(BrowserStore.snappy) { panels.isAdding.toggle() } }
                }
                .padding(.vertical, 1)
            }
            Spacer(minLength: 0)
            Button { panels.hide() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .tooltip("Close panel (⌥⌘P)")
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: panels.activeID)
    }
}

private struct StripButton<Label: View>: View {
    let isSelected: Bool
    let selection: Namespace.ID
    let help: String
    @ViewBuilder let label: Label
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 32, height: 32)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(.primary.opacity(0.1))
                            .matchedGeometryEffect(id: "panel", in: selection)
                    } else if isHovering {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.05))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .tooltip(help)
        .onHover { isHovering = $0 }
    }
}

/// Sitenin kendi simgesi; yüklenemezse adının baş harfi.
struct PanelIcon: View {
    let url: URL
    let name: String
    var size: CGFloat = 18

    var body: some View {
        SiteFavicon(url: url, cornerRadius: 0) {
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.6, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Color.accentColor))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

// MARK: - Web paneli

private struct WebPanelContent: View {
    let panel: WebPanel
    @ObservedObject private var panels = WebPanels.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ToolbarIcon(systemName: "chevron.left", help: "Back") { panels.goBack(panel) }
                ToolbarIcon(systemName: "arrow.clockwise", help: "Reload") { panels.reload(panel) }
                Text(panel.host)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                ToolbarIcon(systemName: panel.isMobile ? "iphone" : "desktopcomputer",
                            help: panel.isMobile ? "Switch to desktop layout" : "Switch to phone layout") {
                    panels.setMobile(!panel.isMobile, for: panel)
                }
                ToolbarIcon(systemName: "arrow.up.forward.square", help: "Open in tab") { panels.openInTab(panel) }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            WebPanelHost(webView: panels.webView(for: panel))
        }
    }
}

private struct ToolbarIcon: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .tooltip(help)
    }
}

private struct WebPanelHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if webView.superview !== container { attach(to: container) }
    }

    private func attach(to container: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }
}

// MARK: - Panel ekleme

private struct AddPanelView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var panels = WebPanels.shared
    @ViewState private var address = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Add Web Panel")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Sites you use often stay open on the right edge; music keeps playing and messages keep coming when you change pages.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Image(systemName: "globe").foregroundStyle(.secondary)
                    TextField("", text: $address)
                        .placeholder("Enter an address, e.g. web.whatsapp.com", isShown: address.isEmpty)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .onSubmit(addTyped)
                    if !address.isEmpty {
                        Button("Add", action: addTyped)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.primary.opacity(0.06)))

                if let tab = store.selectedTab, tab.displayURL != nil {
                    Button { panels.addCurrentPage() } label: {
                        HStack(spacing: 10) {
                            FaviconView(tab: tab, size: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Add this tab as a panel").font(.system(size: 12.5, weight: .medium))
                                Text(tab.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.primary.opacity(0.06)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Suggestions")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
                        ForEach(WebPanels.suggestions, id: \.url) { suggestion in
                            let added = panels.panels.contains { $0.url.host() == URL(string: suggestion.url)?.host() }
                            Button {
                                if let url = URL(string: suggestion.url) {
                                    panels.add(url: url, title: suggestion.name, isMobile: suggestion.isMobile)
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: suggestion.icon)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 44, height: 44)
                                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: suggestion.color).gradient))
                                        .overlay(alignment: .bottomTrailing) {
                                            if added {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(.white, .green)
                                                    .offset(x: 4, y: 4)
                                            }
                                        }
                                    Text(suggestion.name)
                                        .font(.system(size: 10.5))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(added)
                        }
                    }
                }
            }
            .padding(18)
        }
        .scrollIndicators(.never)
    }

    private func addTyped() {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        panels.add(url: URLInput.url(from: text))
        address = ""
    }
}

// MARK: - Notlar

/// Arc'taki Notlar: her alanın kendi not defteri, yazdıkça kaydedilir.
private struct NotesView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var panels = WebPanels.shared
    @ViewState private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        let spaceID = store.currentSpaceID
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Notes")
                    .font(.system(size: 15, weight: .semibold))
                Text("· " + store.currentSpace.name)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let tab = store.selectedTab, let url = tab.displayURL {
                    Button {
                        let link = "[\(tab.title)](\(url.absoluteString))"
                        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + link + "\n"
                        panels.setNote(text, for: spaceID)
                    } label: {
                        Label("Add page", systemImage: "link.badge.plus")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .tooltip("Add the open page's link to the note")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 8)

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Take notes for this space…\nTo-dos, ideas, links.")
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 18)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($isFocused)
                    .padding(.horizontal, 13)
                    .onChange(of: text) { panels.setNote(text, for: spaceID) }
            }

            HStack {
                Text(summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("Saved automatically")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .frame(height: 30)
        }
        .onAppear {
            text = panels.note(for: spaceID)
            Task { @MainActor in isFocused = true }
        }
    }

    private var summary: String {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        return words == 0 ? "Empty" : "\(words) words"
    }
}

/// Kenar çubuğunun altındaki panel düğmesi.
struct SidePanelButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var panels = WebPanels.shared
    @ViewState private var isHovered = false

    var body: some View {
        Button { panels.toggle() } label: {
            Image(systemName: panels.isVisible ? "sidebar.right" : "sidebar.right")
                .font(.system(size: 12.5, weight: .medium))
                .symbolVariant(panels.isVisible ? .fill : .none)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isHovered || panels.isVisible ? store.theme.hoverFill : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(store.theme.foreground.opacity(0.78))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Notes and web panels (⌥⌘P)")
    }
}
