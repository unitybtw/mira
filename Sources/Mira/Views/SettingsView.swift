import SwiftUI
import WebKit

/// ⌘, ile açılan Ayarlar: macOS 26 Liquid Glass yüzen kenar çubuğu, seçili bölüme göre yumuşakça
/// renk değiştiren arka plan ışığı ve yay fizikli yönlü geçişlerle native SwiftUI deneyimi.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance, translation, ai, privacy, passwords, blocker, sites, extensions, about
        var id: String { rawValue }

        var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

        var title: String {
            switch self {
            case .general: "General"
            case .appearance: "Appearance"
            case .translation: "Translation"
            case .ai: "AI"
            case .privacy: "Privacy"
            case .passwords: "Passwords"
            case .blocker: "Ad Blocker"
            case .sites: "Site Permissions"
            case .extensions: "Extensions"
            case .about: "About Mira"
            }
        }

        var subtitle: String {
            switch self {
            case .general: "Default browser, search engine, tabs and video."
            case .appearance: "Light and dark appearance, sidebar style."
            case .translation: "Translate pages on this Mac, without sending them anywhere."
            case .ai: "The local model Mira AI uses, and the browser agent."
            case .privacy: "History, cookies and data stored by websites."
            case .passwords: "Passwords protected by Touch ID, and import from Apple Passwords."
            case .blocker: "Block ads, trackers and cookie banners."
            case .sites: "Camera, microphone, location, JavaScript and site exceptions."
            case .extensions: "Chrome, Firefox and Safari extensions."
            case .about: "Version and app information."
            }
        }

        /// Arama kutusu bu kelimelerle de bulur.
        var keywords: String {
            switch self {
            case .general: "default browser search engine google tab archive pip video link"
            case .appearance: "theme dark light mode sidebar glass arc color"
            case .translation: "language translate translation"
            case .ai: "artificial intelligence ai ollama lm studio apple intelligence agent model chat"
            case .privacy: "history cookies data clear delete privacy"
            case .passwords: "password passcode touch id keychain apple passwords import csv login sign in"
            case .blocker: "ads trackers youtube cookies notifications adblock"
            case .sites: "camera microphone location javascript permission site zoom"
            case .extensions: "extension add-on plugin"
            case .about: "version about"
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape.fill"
            case .appearance: "paintbrush.fill"
            case .translation: "character.bubble.fill"
            case .ai: "sparkles"
            case .privacy: "hand.raised.fill"
            case .passwords: "key.fill"
            case .blocker: "shield.lefthalf.filled"
            case .sites: "globe"
            case .extensions: "puzzlepiece.extension.fill"
            case .about: "info"
            }
        }

        var color: Color {
            switch self {
            case .general: Color(red: 0.45, green: 0.52, blue: 0.65)
            case .appearance: .indigo
            case .translation: .blue
            case .ai: Theme.miraRose
            case .privacy: .cyan
            case .passwords: Color(red: 0.36, green: 0.42, blue: 0.97)
            case .blocker: .green
            case .sites: .orange
            case .extensions: .purple
            case .about: Color(red: 0.42, green: 0.47, blue: 0.56)
            }
        }

        static let groups: [[Pane]] = [
            [.general, .appearance, .translation, .ai],
            [.privacy, .passwords, .blocker, .sites],
            [.extensions, .about],
        ]
    }

    @AppStorage("mira.settings.pane") private var paneID = Pane.general.rawValue
    private var pane: Pane {
        get { Pane(rawValue: paneID) ?? .general }
        nonmutating set { paneID = newValue.rawValue }
    }
    @ViewState private var query = ""
    @ViewState private var direction: CGFloat = 1
    @ViewState private var isSearchFocused = false
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var highlight

    var body: some View {
        ZStack {
            // Pencere arka planı: aktif bölümün rengini taşıyan çok hafif cam atmosferi.
            SettingsBackdrop(accent: pane.color, isDark: colorScheme == .dark)

            HStack(spacing: 0) {
                sidebar
                    .padding(.leading, 10)
                    .padding(.vertical, 10)

                detail
            }
        }
        .ignoresSafeArea()
        .frame(width: 840)
        .frame(minHeight: 620, maxHeight: .infinity)
        .background(SettingsWindowConfigurator(title: pane.title))
    }

    // MARK: Liquid Glass Kenar Çubuğu

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Arama hapı
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSearchFocused ? pane.color : .secondary)
                TextField("Search settings…", text: $query, onEditingChanged: { editing in
                    withAnimation(BrowserStore.snappy) { isSearchFocused = editing }
                })
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                if !query.isEmpty {
                    Button {
                        withAnimation(BrowserStore.snappy) { query = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule().fill(.primary.opacity(isSearchFocused ? 0.09 : 0.055)))
            .overlay(Capsule().strokeBorder(isSearchFocused ? pane.color.opacity(0.45) : .primary.opacity(0.08), lineWidth: 0.8))
            .padding(.horizontal, 10)
            .padding(.top, 42)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(filteredGroups.enumerated()), id: \.offset) { groupIndex, group in
                        VStack(spacing: 3) {
                            ForEach(group) { item in row(item) }
                        }
                        if groupIndex < filteredGroups.count - 1 {
                            Rectangle()
                                .fill(.primary.opacity(0.07))
                                .frame(height: 0.5)
                                .padding(.horizontal, 10)
                        }
                    }
                    if filteredGroups.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                            Text("No matching settings")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 28)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
                .animation(BrowserStore.spring, value: query)
            }
            .scrollIndicators(.never)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassBackground(cornerRadius: 16, tint: pane.color.opacity(Theme.usesGlass ? 0.05 : 0))
        .onChange(of: query) {
            if let first = filteredGroups.first?.first, !filteredGroups.joined().contains(pane) {
                select(first)
            }
        }
    }

    private var filteredGroups: [[Pane]] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return Pane.groups }
        return Pane.groups
            .map { $0.filter { ($0.title + " " + $0.keywords).localizedCaseInsensitiveContains(text) } }
            .filter { !$0.isEmpty }
    }

    private func select(_ target: Pane) {
        guard target != pane else { return }
        direction = target.order >= pane.order ? 1 : -1
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            pane = target
        }
    }

    private func row(_ item: Pane) -> some View {
        let isSelected = item == pane
        return Button {
            select(item)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce, value: isSelected)
                    .frame(width: 24, height: 24)
                    .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .shadow(color: item.color.opacity(isSelected ? 0.45 : 0.16), radius: isSelected ? 5 : 1.5, y: 1)

                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.82))
                    .lineLimit(1)

                Spacer(minLength: 0)

                if isSelected {
                    Circle()
                        .fill(item.color)
                        .frame(width: 5, height: 5)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(item.color.opacity(colorScheme == .dark ? 0.24 : 0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(item.color.opacity(colorScheme == .dark ? 0.42 : 0.28), lineWidth: 0.8)
                        )
                        .matchedGeometryEffect(id: "settings-selection", in: highlight)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowStyle(isSelected: isSelected))
    }

    // MARK: Ayrıntı Alanı

    private var detail: some View {
        VStack(spacing: 0) {
            if pane != .about {
                HStack(spacing: 14) {
                    Image(systemName: pane.icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(pane.color.gradient, in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                .strokeBorder(.white.opacity(0.28), lineWidth: 0.7)
                        )
                        .shadow(color: pane.color.opacity(0.36), radius: 10, y: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(pane.title)
                            .font(.system(size: 21, weight: .bold))
                            .tracking(-0.3)
                        Text(pane.subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 26)
                .padding(.top, 34)
                .padding(.bottom, 10)
                .id("header-" + pane.rawValue)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: direction * 8)),
                    removal: .opacity
                ))
            }

            ZStack(alignment: .top) {
                paneBody
                    .scrollContentBackground(.hidden)
                    .contentMargins(.horizontal, 14, for: .scrollContent)
                    .id(pane)
                    .transition(.asymmetric(
                        insertion: .opacity
                            .combined(with: .offset(y: direction * 16))
                            .combined(with: .scale(scale: 0.985)),
                        removal: .opacity.combined(with: .offset(y: -direction * 10))
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var paneBody: some View {
        switch pane {
        case .general: GeneralSettings()
        case .appearance: AppearanceSettings()
        case .translation: TranslationSettings()
        case .ai: AISettingsPane()
        case .privacy: PrivacySettings()
        case .passwords: PasswordSettings()
        case .blocker: BlockerSettings()
        case .sites: SiteSettings()
        case .extensions: ExtensionSettings()
        case .about: AboutSettings()
        }
    }
}

// MARK: - Arka Plan & Pencere Yapılandırması

private struct SettingsBackdrop: View {
    let accent: Color
    let isDark: Bool

    var body: some View {
        ZStack {
            WindowMaterial()
            RadialGradient(
                colors: [accent.opacity(isDark ? 0.16 : 0.08), .clear],
                center: UnitPoint(x: 0.82, y: 0.14),
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [accent.opacity(isDark ? 0.08 : 0.04), .clear],
                center: UnitPoint(x: 0.12, y: 0.88),
                startRadius: 10,
                endRadius: 420
            )
        }
        .animation(.easeInOut(duration: 0.5), value: accent)
        .ignoresSafeArea()
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct SettingsRowStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        HoverRow(isSelected: isSelected, isPressed: configuration.isPressed) { configuration.label }
    }

    private struct HoverRow<Label: View>: View {
        let isSelected: Bool
        let isPressed: Bool
        @ViewBuilder let label: () -> Label
        @ViewState private var isHovered = false

        var body: some View {
            label()
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.primary.opacity(!isSelected && isHovered ? 0.06 : 0))
                )
                .scaleEffect(isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isPressed)
                .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        }
    }
}

/// Ayarlar penceresinin başlık çubuğunu saydam yapar; kenar çubuğu en üste kadar uzanır.
private struct SettingsWindowConfigurator: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbar = nil
            window.title = title
            window.isMovableByWindowBackground = true
        }
    }
}

extension View {
    /// Bölüm altındaki açıklama: Sistem Ayarları'ndaki gibi sola hizalı, küçük ve soluk.
    func settingsFooter() -> some View {
        font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Bağlantı Yönlendirme

private struct LinkRoutingSection: View {
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var drafts: [UUID: String] = [:]

    var body: some View {
        Section {
            ForEach(store.spaces) { space in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        SpaceIcon(icon: space.icon, size: 13)
                        Text(space.name).fontWeight(.medium)
                    }
                    if let sites = space.linkSites, !sites.isEmpty {
                        FlowSites(sites: sites) { site in
                            withAnimation(BrowserStore.spring) { store.removeLinkSite(site, from: space.id) }
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Add a site, like github.com", text: binding(for: space.id))
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { add(to: space.id) }
                        Button("Add") { add(to: space.id) }
                            .disabled(Space.normalizedSite(drafts[space.id] ?? "") == nil)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Link Routing")
        } footer: {
            Text("When you open a link from another app, sites listed under a space open there in a new tab, whichever space you're in. A site covers its subdomains too. You can also add the current site from the command bar.")
                .settingsFooter()
        }
    }

    private func binding(for id: UUID) -> Binding<String> {
        Binding(get: { drafts[id] ?? "" }, set: { drafts[id] = $0 })
    }

    private func add(to id: UUID) {
        guard let text = drafts[id], Space.normalizedSite(text) != nil else { return }
        withAnimation(BrowserStore.spring) {
            store.addLinkSite(text, to: id)
            drafts[id] = ""
        }
    }
}

private struct FlowSites: View {
    let sites: [String]
    let remove: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sites, id: \.self) { site in
                    HStack(spacing: 5) {
                        Text(site).font(.system(size: 12, weight: .medium))
                        Button { remove(site) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove \(site)")
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .glassCapsule()
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Genel

private struct GeneralSettings: View {
    @ObservedObject private var preferences = Preferences.shared
    @AppStorage("mira.searchSuggestions") private var suggestionsEnabled = true
    @ViewState private var isDefault = Preferences.shared.isDefaultBrowser

    var body: some View {
        Form {
            Section {
                LabeledContent("Default browser") {
                    if isDefault {
                        Label("Mira is the default browser", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    } else {
                        GlassActionButton(title: "Make Default", prominent: true) {
                            Task {
                                await preferences.makeDefaultBrowser()
                                withAnimation(BrowserStore.spring) { isDefault = preferences.isDefaultBrowser }
                            }
                        }
                    }
                }
                Picker("Links opened from other apps", selection: $preferences.externalLinkMode) {
                    ForEach(ExternalLinkMode.allCases) { Text($0.name).tag($0) }
                }
            }
            LinkRoutingSection()
            Section {
                Picker("Search engine", selection: $preferences.searchEngine) {
                    ForEach(SearchEngine.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Show search suggestions while typing", isOn: $suggestionsEnabled)
            } header: {
                Text("Search")
            } footer: {
                Text("What you type is sent to the selected search engine to get suggestions. Private windows never ask for suggestions.")
                    .settingsFooter()
            }
            Section {
                Picker("Archive unused tabs", selection: $preferences.archiveAfterHours) {
                    Text("After 12 hours").tag(12)
                    Text("After 24 hours").tag(24)
                    Text("After 7 days").tag(24 * 7)
                    Text("After 30 days").tag(24 * 30)
                    Text("Never").tag(0)
                }
                Picker("Put unused tabs to sleep", selection: $preferences.sleepAfterMinutes) {
                    Text("After 15 minutes").tag(15)
                    Text("After 30 minutes").tag(30)
                    Text("After 1 hour").tag(60)
                    Text("After 3 hours").tag(180)
                    Text("Never").tag(0)
                }
                Toggle("Keep video playing in Picture in Picture when you leave its tab", isOn: $preferences.autoPictureInPicture)
                Toggle("Start loading the top suggestion while you type", isOn: $preferences.preloadsTopResult)
            } header: {
                Text("Tabs and Media")
            } footer: {
                Text("A sleeping tab is freed from memory and reloads when you click it; tabs playing audio, using the camera or holding typed text never sleep. Pinned tabs and favorites are never archived. When you leave the tab of a video playing with sound, it keeps playing in Mira's floating Liquid Glass window. Sites you have visited or bookmarked start loading as soon as they are the top suggestion, so they open instantly when you press Return.")
                    .settingsFooter()
            }
        }
        .formStyle(.grouped)
        .onAppear { isDefault = preferences.isDefaultBrowser }
    }
}

// MARK: - Görünüm

private struct AppearanceSettings: View {
    @ObservedObject private var preferences = Preferences.shared
    @Namespace private var themeRing
    @Namespace private var sidebarRing

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    ForEach(AppearanceMode.allCases) { mode in
                        AppearanceTile(mode: mode, isSelected: preferences.appearance == mode, ring: themeRing) {
                            withAnimation(BrowserStore.spring) { preferences.appearance = mode }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } header: {
                Text("Theme")
            } footer: {
                Text("System: when macOS switches between light and dark, Mira, space colors and websites switch too.")
                    .settingsFooter()
            }

            if Theme.usesGlass {
                Section {
                    HStack(spacing: 14) {
                        ForEach(SidebarStyle.allCases) { style in
                            SidebarStyleTile(style: style, isSelected: preferences.sidebarStyle == style, ring: sidebarRing) {
                                withAnimation(BrowserStore.spring) { preferences.sidebarStyle = style }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                } header: {
                    Text("Sidebar Style")
                } footer: {
                    Text("Arc: the sidebar takes the space's color and blends with the window; the page floats on top as a card. Liquid Glass: the sidebar is a separate macOS 26 glass panel.")
                        .settingsFooter()
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceTile: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let ring: Namespace.ID
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(width: 116, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2.5)
                                .matchedGeometryEffect(id: "appearance-ring", in: ring)
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(hovering ? 0.25 : 0.12), lineWidth: 1)
                        }
                    }
                    .shadow(color: isSelected ? Color.accentColor.opacity(0.24) : .black.opacity(0.08), radius: isSelected ? 10 : 4, y: 3)
                    .scaleEffect(isSelected ? 1.02 : (hovering ? 1.0 : 0.97))

                Text(mode.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .onHover { value in withAnimation(BrowserStore.snappy) { hovering = value } }
    }

    @ViewBuilder
    private var preview: some View {
        switch mode {
        case .light: miniWindow(dark: false)
        case .dark: miniWindow(dark: true)
        default:
            HStack(spacing: 0) {
                miniWindow(dark: false).frame(width: 58).clipped()
                miniWindow(dark: true).frame(width: 58).clipped()
            }
        }
    }

    private func miniWindow(dark: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.22, green: 0.23, blue: 0.34), Color(red: 0.17, green: 0.18, blue: 0.26)]
                    : [Color(red: 0.87, green: 0.89, blue: 0.95), Color(red: 0.91, green: 0.90, blue: 0.96)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 2.5) {
                        Circle().fill(.red.opacity(0.85)).frame(width: 4, height: 4)
                        Circle().fill(.yellow.opacity(0.85)).frame(width: 4, height: 4)
                        Circle().fill(.green.opacity(0.85)).frame(width: 4, height: 4)
                    }
                    RoundedRectangle(cornerRadius: 2).fill(dark ? .white.opacity(0.18) : .white.opacity(0.8)).frame(height: 6)
                    RoundedRectangle(cornerRadius: 2).fill(dark ? .white.opacity(0.1) : .black.opacity(0.08)).frame(width: 18, height: 4)
                    Spacer()
                }
                .padding(5)
                .frame(width: 34)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(dark ? Color(white: 0.12) : Color.white)
                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
            }
            .padding(5)
        }
    }
}

private struct SidebarStyleTile: View {
    let style: SidebarStyle
    let isSelected: Bool
    let ring: Namespace.ID
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    LinearGradient(
                        colors: [Color.indigo.opacity(0.42), Color.purple.opacity(0.32)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    HStack(spacing: style == .glass ? 6 : 0) {
                        RoundedRectangle(cornerRadius: style == .glass ? 6 : 0, style: .continuous)
                            .fill(style == .glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.clear))
                            .overlay {
                                if style == .glass {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(.white.opacity(0.45), lineWidth: 0.7)
                                }
                            }
                            .frame(width: 52)
                            .padding(.vertical, style == .glass ? 5 : 0)
                            .padding(.leading, style == .glass ? 5 : 0)

                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor).opacity(0.94))
                            .padding(5)
                    }
                }
                .frame(height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2.2)
                            .matchedGeometryEffect(id: "sidebar-ring", in: ring)
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(hovering ? 0.25 : 0.12), lineWidth: 1)
                    }
                }
                .scaleEffect(isSelected ? 1.01 : 0.98)

                Text(style == .arc ? "Arc (Blended)" : "Liquid Glass Panel")
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .onHover { value in withAnimation(BrowserStore.snappy) { hovering = value } }
    }
}

// MARK: - Çeviri

private struct TranslationSettings: View {
    @ObservedObject private var translator = PageTranslator.shared
    @AppStorage("mira.translate.target") private var target = ""
    @AppStorage("mira.translate.offer") private var offers = true

    private static let languages = ["tr", "en", "de", "fr", "es", "it", "pt", "nl", "pl", "ru", "uk", "ar", "zh", "ja", "ko", "hi", "id", "th", "vi"]

    var body: some View {
        Form {
            Section {
                Picker("Translate pages into", selection: $target) {
                    Text("Automatic (\(PageTranslator.name(of: PageTranslator.defaultTarget)))").tag("")
                    Divider()
                    ForEach(Self.languages, id: \.self) { code in
                        Text(PageTranslator.name(of: Locale.Language(identifier: code))).tag(code)
                    }
                }
                Toggle("Show the translate button on pages in other languages", isOn: $offers)
            } footer: {
                Text("Translation runs on this Mac with Apple's translation engine; page text is never sent to a server. The first time you translate a language, macOS offers to download its language pack.")
                    .settingsFooter()
            }
            Section {
                if translator.alwaysTranslate.isEmpty {
                    Text("None yet. Add one with the \"Always translate\" switch in the translation panel.")
                        .foregroundStyle(.secondary)
                }
                ForEach(translator.alwaysTranslate.sorted(), id: \.self) { code in
                    HStack {
                        Text(PageTranslator.name(of: Locale.Language(identifier: code)))
                        Spacer()
                        Button("Remove") { withAnimation(BrowserStore.spring) { translator.setAlwaysTranslate(code, false) } }
                    }
                }
            } header: {
                Text("Always translated languages")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Hakkında (Animasyonlu Liquid Glass Vitrin)

private struct AboutSettings: View {
    @ViewState private var appeared = false
    @ViewState private var iconHovered = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color.cyan.opacity(0.28), Color.indigo.opacity(0.14), .clear], center: .center, startRadius: 10, endRadius: 96))
                    .frame(width: 192, height: 192)
                    .scaleEffect(iconHovered ? 1.08 : 1)

                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                    .scaleEffect(iconHovered ? 1.06 : 1)
                    .rotationEffect(.degrees(iconHovered ? -3 : 0))
            }
            .onHover { hovering in withAnimation(BrowserStore.spring) { iconHovered = hovering } }
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared ? 1 : 0.9)

            VStack(spacing: 6) {
                Text("Mira")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.5)
                Text(version)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .glassCapsule()
                    .textSelection(.enabled)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 10)

            Text("A fast, calm browser that respects your privacy.\nBuilt-in ad blocker, on-device AI, translation and Liquid Glass design.")
                .multilineTextAlignment(.center)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)

            HStack(spacing: 8) {
                ForEach(["SwiftUI", "WebKit", "Local AI", "Liquid Glass"], id: \.self) { pill in
                    Text(pill)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassCapsule()
                }
            }
            .padding(.top, 4)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)

            Spacer()

            Text("macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · WebKit")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { appeared = true }
        }
    }
}

// MARK: - Gizlilik

private struct PrivacySettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var confirmsDataRemoval = false

    var body: some View {
        Form {
            Section {
                LabeledContent("History") {
                    GlassActionButton(title: "Clear History", systemImage: "clock.arrow.circlepath") {
                        HistoryStore.shared.clear()
                        store.showToast("History cleared", icon: "clock.arrow.circlepath")
                    }
                }
                LabeledContent("Cookies and website data") {
                    GlassActionButton(title: "Delete All…", systemImage: "trash", role: .destructive) {
                        confirmsDataRemoval = true
                    }
                }
            } footer: {
                Text("Deleting website data signs you out of every site.")
                    .settingsFooter()
            }
        }
        .formStyle(.grouped)
        .alert("Delete all cookies and website data?", isPresented: $confirmsDataRemoval) {
            Button("Delete", role: .destructive) {
                Task {
                    await WebsiteData.removeAll()
                    store.showToast("Website data deleted", icon: "trash")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone; you'll be signed out of open sessions.")
        }
    }
}

// MARK: - Site İzinleri

private struct SiteSettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared

    var body: some View {
        Form {
            Section {
                if permissions.hosts.isEmpty {
                    Text("No sites have custom settings yet. Use the lock icon in the address bar to change a site's permissions, JavaScript, ad blocker and zoom.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(permissions.hosts, id: \.self) { host in
                        SiteSettingsRow(host: host, summary: summary(for: host))
                    }
                }
            } header: {
                Text("Site Settings")
            }
        }
        .formStyle(.grouped)
    }

    private func summary(for host: String) -> String {
        var parts = MediaDevice.rememberable.compactMap { device in
            permissions.state(of: device, for: host).map { "\(device.name): \($0 ? "Allowed" : "Blocked")" }
        }
        if !permissions.isJavaScriptEnabled(for: host) { parts.append("JavaScript off") }
        if !permissions.isBlockerEnabled(for: host) { parts.append("Ad blocker off") }
        let zoom = SiteZoom.value(for: host)
        if abs(zoom - 1) > 0.001 { parts.append("Zoom \(Int((zoom * 100).rounded()))%") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Reklam Engelleyici

private struct BlockerSettings: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: store.isBlockerEnabled ? "shield.lefthalf.filled.badge.checkmark" : "shield.slash")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(store.isBlockerEnabled ? .green : .secondary)
                        .symbolEffect(.bounce, value: store.isBlockerEnabled)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 34)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.isBlockerEnabled ? "Protection Active" : "Protection Paused")
                            .font(.system(size: 14, weight: .semibold))
                            .contentTransition(.opacity)
                        Text(store.isBlockerEnabled ? "Blocking ads, trackers, and cookie prompts locally." : "Turn on to resume blocking across all tabs.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { store.isBlockerEnabled },
                        set: { if $0 != store.isBlockerEnabled { withAnimation(BrowserStore.spring) { store.toggleBlocker() } } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.vertical, 4)

                ForEach(BlockerCategory.allCases) { category in
                    Toggle(isOn: Binding(
                        get: { ContentBlocker.shared.isOn(category) },
                        set: { on in withAnimation(BrowserStore.snappy) { store.setBlockerCategory(category, on) } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.name)
                            Text(category.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!store.isBlockerEnabled)
                    .opacity(store.isBlockerEnabled ? 1 : 0.45)
                    .padding(.leading, 8)
                }
            } header: {
                Text("Ad Blocker")
            } footer: {
                Text("If a site breaks, turn it off for just that site from the lock icon in the address bar.")
                    .settingsFooter()
            }
        }
        .formStyle(.grouped)
        .animation(BrowserStore.spring, value: store.isBlockerEnabled)
    }
}

private struct SiteSettingsRow: View {
    let host: String
    let summary: String
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared
    @ViewState private var isExpanded = false

    private enum Choice: Hashable { case ask, allow, block }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(MediaDevice.rememberable, id: \.self) { device in
                Picker(selection: choice(for: device)) {
                    Text("Ask").tag(Choice.ask)
                    Text("Allow").tag(Choice.allow)
                    Text("Block").tag(Choice.block)
                } label: {
                    Label(device.name, systemImage: device.icon)
                }
            }
            Toggle(isOn: Binding(
                get: { permissions.isJavaScriptEnabled(for: host) },
                set: { permissions.setJavaScript($0, for: host) }
            )) { Label("JavaScript", systemImage: "curlybraces") }
            Toggle(isOn: Binding(
                get: { permissions.isBlockerEnabled(for: host) },
                set: { permissions.setBlocker($0, for: host); store.blockerSettingsChanged() }
            )) { Label("Ad blocker", systemImage: "shield.lefthalf.filled") }
            HStack {
                Spacer()
                Button("Reset this site's settings", role: .destructive) {
                    withAnimation(BrowserStore.spring) { permissions.remove(host: host) }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(host)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func choice(for device: MediaDevice) -> Binding<Choice> {
        Binding(
            get: {
                switch permissions.state(of: device, for: host) {
                case .some(true): .allow
                case .some(false): .block
                case .none: .ask
                }
            },
            set: { choice in
                switch choice {
                case .ask: permissions.clear(device, for: host)
                case .allow: permissions.set(true, for: host, devices: [device])
                case .block: permissions.set(false, for: host, devices: [device])
                }
            }
        )
    }
}

@MainActor
enum WebsiteData {
    static func removeAll() async {
        SiteZoom.removeAll()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
        for identifier in await WKWebsiteDataStore.allDataStoreIdentifiers {
            await WKWebsiteDataStore(forIdentifier: identifier).removeData(ofTypes: types, modifiedSince: .distantPast)
        }
    }
}

// MARK: - Eklentiler

private struct ExtensionSettings: View {
    @ObservedObject private var extensions = ExtensionManager.shared

    var body: some View {
        Form {
            Section {
                if extensions.installed.isEmpty {
                    Text("No extensions installed.")
                        .foregroundStyle(.secondary)
                }
                ForEach(extensions.installed) { item in
                    HStack(spacing: 10) {
                        ExtensionIcon(item: item, size: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        if item.context.optionsPageURL != nil {
                            Button("Options") { extensions.openOptions(item) }
                        }
                        Button("Remove") { withAnimation(BrowserStore.spring) { extensions.uninstall(item) } }
                    }
                }
            } header: {
                Text("Extensions")
            } footer: {
                Text("You can load WebExtension-format extensions used by Chrome, Firefox and Safari: choose an unpacked folder (containing manifest.json) or a .zip file.")
                    .settingsFooter()
            }
            Section {
                GlassActionButton(title: "Load Extension…", systemImage: "puzzlepiece.extension", prominent: true) {
                    extensions.chooseAndInstall()
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Yapay Zekâ

private struct AISettingsPane: View {
    @ObservedObject private var settings = AISettings.shared

    var body: some View {
        Form {
            Section {
                ForEach(AIProviderKind.allCases) { kind in
                    ProviderRow(kind: kind, isSelected: settings.provider == kind, status: status(of: kind)) {
                        withAnimation(BrowserStore.spring) { settings.provider = kind }
                    }
                }
            } header: {
                Text("Model")
            } footer: {
                Text("Mira AI only uses models that run on this Mac. Your questions and page content are never sent to a server, and chats aren't saved.")
                    .settingsFooter()
            }

            if settings.provider == .ollama {
                Section {
                    if settings.ollamaModels.isEmpty {
                        Text(settings.ollamaState == .running ? "Ollama is running but has no models." : "Ollama isn't running.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Model", selection: $settings.ollamaModel) {
                            ForEach(settings.ollamaModels, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    LabeledContent("To download a model") {
                        Text("ollama pull qwen3:4b").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    }
                    GlassActionButton(title: "Refresh", systemImage: "arrow.clockwise") {
                        Task { await settings.refreshOllama() }
                    }
                } header: {
                    Text("Ollama")
                } footer: {
                    Text("Install Ollama from ollama.com, open it, then download a model in Terminal. With 16 GB of RAM, qwen3:4b, gemma3:4b or llama3.2:3b are good choices; Qwen is recommended for the agent.")
                        .settingsFooter()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if settings.provider == .openAI {
                Section {
                    TextField("Server address", text: $settings.openAIBase)
                        .onSubmit { Task { await settings.refreshOpenAI() } }
                    if settings.openAIModels.isEmpty {
                        Text(settings.openAIState == .running ? "No models loaded on the server." : "No server is running at this address.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Model", selection: $settings.openAIModel) {
                            ForEach(settings.openAIModels, id: \.self) { Text($0).tag($0) }
                        }
                    }
                    GlassActionButton(title: "Refresh", systemImage: "arrow.clockwise") {
                        Task { await settings.refreshOpenAI() }
                    }
                } header: {
                    Text("LM Studio")
                } footer: {
                    Text("Load a model in LM Studio and start the server from the Developer tab. Other OpenAI-compatible local servers (llama.cpp, Jan…) work too.")
                        .settingsFooter()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Section {
                Toggle("Ask before buying, sending, deleting or signing in", isOn: $settings.agentConfirms)
                Stepper(value: $settings.agentMaxSteps, in: 5...40, step: 5) {
                    LabeledContent("Max steps per task", value: "\(settings.agentMaxSteps) steps")
                }
            } header: {
                Text("Agent")
            } footer: {
                Text("The agent opens pages, clicks and types for you with Mira's 3D AI cursor. It never types into sensitive fields like passwords, cards or ID details; it leaves those steps to you.")
                    .settingsFooter()
            }

            Section {
                LabeledContent("Toggle Mira AI", value: "⌘E")
                LabeledContent("Open in agent mode", value: "⇧⌘E")
            } header: {
                Text("Shortcuts")
            }
        }
        .formStyle(.grouped)
        .animation(BrowserStore.spring, value: settings.provider)
        .task { await settings.refresh() }
    }

    private func status(of kind: AIProviderKind) -> (ok: Bool?, text: String) {
        switch kind {
        case .apple:
            let status = settings.appleStatus
            return (status.isAvailable, status.message)
        case .ollama:
            switch settings.ollamaState {
            case .running: return (!settings.ollamaModels.isEmpty, settings.ollamaModels.isEmpty ? "Running, no models" : "\(settings.ollamaModels.count) models")
            case .notRunning: return (false, "Not running")
            default: return (nil, "Checking…")
            }
        case .openAI:
            switch settings.openAIState {
            case .running: return (!settings.openAIModels.isEmpty, settings.openAIModels.isEmpty ? "Running, no models" : "\(settings.openAIModels.count) models")
            case .notRunning: return (false, "Not running")
            default: return (nil, "Checking…")
            }
        }
    }
}

private struct ProviderRow: View {
    let kind: AIProviderKind
    let isSelected: Bool
    let status: (ok: Bool?, text: String)
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? Theme.miraRose : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(kind.name).font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        HStack(spacing: 4) {
                            Circle()
                                .fill(status.ok == nil ? Color.secondary : status.ok! ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(status.text)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.primary.opacity(0.05)))
                    }
                    Text(kind.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.miraRose.opacity(0.08) : .primary.opacity(hovering ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
        .onHover { value in withAnimation(.easeOut(duration: 0.12)) { hovering = value } }
    }
}
