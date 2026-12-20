import SwiftUI
import WebKit

/// ⌘, ile açılan Ayarlar: macOS Sistem Ayarları düzeni. Solda aranabilir bölümler,
/// sağda bölüm başlığı ve gruplanmış ayarlar.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance, translation, ai, privacy, passwords, blocker, sites, extensions, about
        var id: String { rawValue }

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
            case .general: Color(white: 0.55)
            case .appearance: .indigo
            case .translation: .blue
            case .ai: .pink
            case .privacy: .cyan
            case .passwords: Color(red: 0.36, green: 0.42, blue: 0.97)
            case .blocker: .green
            case .sites: .orange
            case .extensions: .purple
            case .about: Color(white: 0.45)
            }
        }

        static let groups: [[Pane]] = [[.general, .appearance, .translation, .ai], [.privacy, .passwords, .blocker, .sites], [.extensions, .about]]
    }

    @AppStorage("mira.settings.pane") private var paneID = Pane.general.rawValue
    private var pane: Pane {
        get { Pane(rawValue: paneID) ?? .general }
        nonmutating set { paneID = newValue.rawValue }
    }
    @ViewState private var query = ""
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().ignoresSafeArea()
            detail
        }
        .ignoresSafeArea()
        .frame(width: 800)
        .frame(minHeight: 600, maxHeight: .infinity)
        .background(SettingsWindowConfigurator(title: pane.title))
    }

    // MARK: Kenar çubuğu

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 52)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(filteredGroups.enumerated()), id: \.offset) { _, group in
                        VStack(spacing: 2) {
                            ForEach(group) { item in row(item) }
                        }
                    }
                    if filteredGroups.isEmpty {
                        Text("No results")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 20)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
        }
        .frame(width: 236)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(SidebarMaterial().ignoresSafeArea())
        .onChange(of: query) {
            if let first = filteredGroups.first?.first, !filteredGroups.joined().contains(pane) {
                withAnimation(.snappy(duration: 0.25)) { pane = first }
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

    private func row(_ item: Pane) -> some View {
        let isSelected = item == pane
        return Button {
            withAnimation(.snappy(duration: 0.28)) { pane = item }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 32)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.gradient)
                        .matchedGeometryEffect(id: "selection", in: highlight)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowStyle(isSelected: isSelected))
    }

    // MARK: Ayrıntı

    private var detail: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: pane.icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(pane.color.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .shadow(color: pane.color.opacity(0.35), radius: 8, y: 3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(pane.title)
                        .font(.system(size: 20, weight: .bold))
                    Text(pane.subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.top, 40)
            .padding(.bottom, 4)
            .id("header-" + pane.rawValue)
            .transition(.opacity)
            // "Hakkında" kendi büyük logosunu gösterir.
            .opacity(pane == .about ? 0 : 1)
            .frame(height: pane == .about ? 0 : nil)
            .clipped()

            Group {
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
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .id(pane)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
    }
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
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.primary.opacity(!isSelected && isHovered ? 0.06 : 0))
                )
                .scaleEffect(isPressed ? 0.98 : 1)
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isPressed)
                .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        }
    }
}

/// macOS kenar çubuğu malzemesi (Sistem Ayarları'ndaki yarı saydam zemin).
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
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

/// Bağlantı yönlendirme: her alan için, başka uygulamalardan gelen bağlantıları o alanda açılan siteler.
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
                        FlowSites(sites: sites) { store.removeLinkSite($0, from: space.id) }
                    }
                    HStack {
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
        store.addLinkSite(text, to: id)
        drafts[id] = ""
    }
}

/// Site etiketleri; her birinin yanında kaldırma düğmesi.
private struct FlowSites: View {
    let sites: [String]
    let remove: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sites, id: \.self) { site in
                    HStack(spacing: 4) {
                        Text(site).font(.system(size: 12))
                        Button { remove(site) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove \(site)")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.quaternary))
                }
            }
        }
    }
}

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
                    } else {
                        Button("Make Default") {
                            Task {
                                await preferences.makeDefaultBrowser()
                                isDefault = preferences.isDefaultBrowser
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
                Text("A sleeping tab is freed from memory and reloads when you click it; tabs playing audio, using the camera or holding typed text never sleep. Pinned tabs and favorites are never archived. When you leave the tab of a video playing with sound, it keeps playing in a corner of the screen. Sites you have visited or bookmarked start loading as soon as they are the top suggestion, so they open instantly when you press Return.")
                    .settingsFooter()
            }
        }
        .formStyle(.grouped)
        .onAppear { isDefault = preferences.isDefaultBrowser }
    }
}

private struct AppearanceSettings: View {
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    ForEach(AppearanceMode.allCases) { mode in
                        AppearanceTile(mode: mode, isSelected: preferences.appearance == mode) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { preferences.appearance = mode }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            } header: {
                Text("Theme")
            } footer: {
                Text("System: when macOS switches between light and dark, Mira, space colors and websites switch too.")
                    .settingsFooter()
            }
            if Theme.usesGlass {
                Section {
                    Picker("Sidebar", selection: $preferences.sidebarStyle) {
                        ForEach(SidebarStyle.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                } footer: {
                    Text("Arc: the sidebar takes the space's color and blends with the window; the page floats on top as a card. Liquid Glass: the sidebar is a separate macOS 26 glass panel.")
                        .settingsFooter()
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Sistem Ayarları'ndaki gibi küçük pencere önizlemeli görünüm seçimi.
private struct AppearanceTile: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                preview
                    .frame(width: 104, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: isSelected ? 2.5 : 1)
                    )
                    .scaleEffect(isSelected ? 1 : 0.97)
                Text(mode.name)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var preview: some View {
        switch mode {
        case .light: window(dark: false)
        case .dark: window(dark: true)
        default:
            HStack(spacing: 0) {
                window(dark: false).frame(width: 52).clipped()
                window(dark: true).frame(width: 52).clipped()
            }
        }
    }

    private func window(dark: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            (dark ? Color(white: 0.16) : Color(white: 0.93))
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(dark ? Color(white: 0.24) : .white.opacity(0.9)).frame(width: 26)
                RoundedRectangle(cornerRadius: 3).fill(dark ? Color(white: 0.3) : .white)
            }
            .padding(6)
        }
    }
}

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
                        Button("Remove") { withAnimation { translator.setAlwaysTranslate(code, false) } }
                    }
                }
            } header: {
                Text("Always translated languages")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettings: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            VStack(spacing: 4) {
                Text("Mira")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                Text(version)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text("A fast, calm browser that respects your privacy.\nBuilt-in ad blocker, on-device translation and Liquid Glass design.")
                .multilineTextAlignment(.center)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text("macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · WebKit")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PrivacySettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared
    @ViewState private var confirmsDataRemoval = false

    var body: some View {
        Form {
            Section {
                LabeledContent("History") {
                    Button("Clear History") {
                        HistoryStore.shared.clear()
                        store.showToast("History cleared", icon: "clock.arrow.circlepath")
                    }
                }
                LabeledContent("Cookies and website data") {
                    Button("Delete All…") { confirmsDataRemoval = true }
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

private struct BlockerSettings: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Form {
            Section {
                Toggle("Ad blocker", isOn: Binding(
                    get: { store.isBlockerEnabled },
                    set: { if $0 != store.isBlockerEnabled { store.toggleBlocker() } }
                ))
                ForEach(BlockerCategory.allCases) { category in
                    Toggle(isOn: Binding(
                        get: { ContentBlocker.shared.isOn(category) },
                        set: { store.setBlockerCategory(category, $0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.name)
                            Text(category.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!store.isBlockerEnabled)
                    .padding(.leading, 12)
                }
            } header: {
                Text("Ad Blocker")
            } footer: {
                Text("If a site breaks, turn it off for just that site from the lock icon in the address bar.")
                    .settingsFooter()
            }
        }
        .formStyle(.grouped)
    }
}

/// Ayarlar'daki site satırı: açılınca o sitenin tüm izinleri buradan değiştirilir.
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
                    withAnimation { permissions.remove(host: host) }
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
                        Button("Remove") { extensions.uninstall(item) }
                    }
                }
            } header: {
                Text("Extensions")
            } footer: {
                Text("You can load WebExtension-format extensions used by Chrome, Firefox and Safari: choose an unpacked folder (containing manifest.json) or a .zip file.")
                    .settingsFooter()
            }
            Section {
                Button("Load Extension…") { extensions.chooseAndInstall() }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Yapay zekâ

private struct AISettingsPane: View {
    @ObservedObject private var settings = AISettings.shared

    var body: some View {
        Form {
            Section {
                ForEach(AIProviderKind.allCases) { kind in
                    ProviderRow(kind: kind, isSelected: settings.provider == kind, status: status(of: kind)) {
                        withAnimation(.snappy(duration: 0.2)) { settings.provider = kind }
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
                    Button("Refresh") { Task { await settings.refreshOllama() } }
                } header: {
                    Text("Ollama")
                } footer: {
                    Text("Install Ollama from ollama.com, open it, then download a model in Terminal. With 16 GB of RAM, qwen3:4b, gemma3:4b or llama3.2:3b are good choices; Qwen is recommended for the agent.")
                        .settingsFooter()
                }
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
                    Button("Refresh") { Task { await settings.refreshOpenAI() } }
                } header: {
                    Text("LM Studio")
                } footer: {
                    Text("Load a model in LM Studio and start the server from the Developer tab. Other OpenAI-compatible local servers (llama.cpp, Jan…) work too.")
                        .settingsFooter()
                }
            }

            Section {
                Toggle("Ask before buying, sending, deleting or signing in", isOn: $settings.agentConfirms)
                Stepper(value: $settings.agentMaxSteps, in: 5...40, step: 5) {
                    LabeledContent("Max steps per task", value: "\(settings.agentMaxSteps) steps")
                }
            } header: {
                Text("Agent")
            } footer: {
                Text("The agent opens pages, clicks and types for you. It never types into sensitive fields like passwords, cards or ID details; it leaves those steps to you. While it works, the tab glows and you can stop it at any time.")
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

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(kind.name).font(.system(size: 13, weight: .medium))
                        HStack(spacing: 4) {
                            Circle()
                                .fill(status.ok == nil ? Color.secondary : status.ok! ? Color.green : Color.orange)
                                .frame(width: 6, height: 6)
                            Text(status.text)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(kind.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
