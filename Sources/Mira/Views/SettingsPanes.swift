import SwiftUI
import WebKit

// Ayarlar'ın bölümleri. Hepsi gruplu Form: satır, anahtar ve menüler sistemin kendi denetimleridir.

// MARK: - Genel

struct GeneralSettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var preferences = Preferences.shared
    @AppStorage("mira.searchSuggestions") private var suggestionsEnabled = true
    @ViewState private var isDefault = Preferences.shared.isDefaultBrowser
    @ViewState private var arcResult: String?
    @ViewState private var bookmarkResult: String?

    var body: some View {
        Form {
            SettingsHeader(pane: .general)

            Section {
                LabeledContent("Default browser") {
                    if isDefault {
                        Label("Mira", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Make Default…") {
                            Task {
                                await preferences.makeDefaultBrowser()
                                withAnimation(BrowserStore.snappy) { isDefault = preferences.isDefaultBrowser }
                            }
                        }
                    }
                }
            }

            Section {
                Picker("Search engine", selection: $preferences.searchEngine) {
                    ForEach(SearchEngine.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Show search suggestions", isOn: $suggestionsEnabled)
            } footer: {
                Text("Suggestions send what you type to your search engine. Private windows never do.")
                    .settingsFooter()
            }

            SearchShortcutsSection()

            Section("Import") {
                LabeledContent {
                    Button("Import…") {
                        Task {
                            guard let summary = await store.importFromArc() else { return }
                            withAnimation(BrowserStore.snappy) {
                                arcResult = summary.isEmpty ? "Everything is already here" : "Added \(summary.text)"
                            }
                        }
                    }
                } label: {
                    Text("Arc")
                    Text(arcResult ?? "Spaces, folders, pinned tabs and favorites")
                }
                LabeledContent {
                    Menu("Import") {
                        ForEach(BookmarkStore.chromiumSources, id: \.name) { source in
                            Button(source.name) {
                                report(BookmarkStore.shared.importChromium(from: source.url, source: source.name))
                            }
                        }
                        if !BookmarkStore.chromiumSources.isEmpty { Divider() }
                        Button("HTML File…") {
                            if let count = store.importBookmarksFromFile() { report(count) }
                        }
                    }
                    .fixedSize()
                } label: {
                    Text("Bookmarks")
                    Text(bookmarkResult ?? "From another browser on this Mac or an exported file")
                }
            }
        }
        // Varsayılan tarayıcı Sistem Ayarları'ndan da değişebilir.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isDefault = preferences.isDefaultBrowser
        }
    }

    private func report(_ count: Int) {
        withAnimation(BrowserStore.snappy) {
            bookmarkResult = count == 0 ? "No new bookmarks found" : "Added \(count) bookmark\(count == 1 ? "" : "s")"
        }
    }
}

/// Kişisel arama kısayolları: "docs swift" yazınca o sitede aranır.
private struct SearchShortcutsSection: View {
    @ObservedObject private var shortcuts = CustomShortcuts.shared
    @ViewState private var keyword = ""
    @ViewState private var address = ""
    @ViewState private var problem: CustomShortcut.Problem?
    @ViewState private var showsBuiltIn = false

    var body: some View {
        Section {
            ForEach(shortcuts.all) { shortcut in
                HStack(spacing: 10) {
                    if let home = shortcut.home { PanelIcon(url: home, name: shortcut.name, size: 20) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shortcut.name)
                        Text(shortcut.template)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Text(shortcut.keyword).foregroundStyle(.secondary)
                    Button {
                        withAnimation(BrowserStore.snappy) { shortcuts.remove(shortcut) }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .tooltip("Remove “\(shortcut.keyword)”")
                }
            }
            HStack {
                TextField("Keyword", text: $keyword, prompt: Text("docs"))
                    .labelsHidden()
                    .frame(width: 80)
                    .onSubmit(add)
                TextField("Address", text: $address, prompt: Text("example.com/search?q=%s"))
                    .labelsHidden()
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(keyword.isEmpty || address.isEmpty)
            }
            DisclosureGroup("Built-in shortcuts", isExpanded: $showsBuiltIn) {
                ForEach(SiteShortcuts.all, id: \.keyword) { LabeledContent($0.name, value: $0.keyword) }
            }
        } header: {
            Text("Search Shortcuts")
        } footer: {
            Text(problem?.rawValue ?? "Type the keyword and a space in the address bar to search that site. %s stands for what you type.")
                .foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .settingsFooter()
        }
        .onChange(of: keyword + address) { problem = nil }
    }

    private func add() {
        switch CustomShortcut.make(keyword: keyword, address: address) {
        case .success(let shortcut):
            withAnimation(BrowserStore.snappy) { shortcuts.add(shortcut) }
            keyword = ""
            address = ""
        case .failure(let invalid):
            problem = invalid.problem
        }
    }
}

// MARK: - Sekmeler

struct TabSettings: View {
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        Form {
            SettingsHeader(pane: .tabs)

            Section {
                Picker("Put unused tabs to sleep", selection: $preferences.sleepAfterMinutes) {
                    Text("After 15 minutes").tag(15)
                    Text("After 30 minutes").tag(30)
                    Text("After 1 hour").tag(60)
                    Text("After 3 hours").tag(180)
                    Divider()
                    Text("Never").tag(0)
                }
            } footer: {
                Text("Sleeping tabs free up memory and reload when you click them. Tabs that are playing audio, using the camera or holding text you typed stay awake.")
                    .settingsFooter()
            }

            Section {
                Picker("Archive unused tabs", selection: $preferences.archiveAfterHours) {
                    Text("After 12 hours").tag(12)
                    Text("After 24 hours").tag(24)
                    Text("After 7 days").tag(24 * 7)
                    Text("After 30 days").tag(24 * 30)
                    Divider()
                    Text("Never").tag(0)
                }
            } footer: {
                Text("Archived tabs move to the Library. Pinned tabs and favorites are never archived.")
                    .settingsFooter()
            }

            Section {
                Toggle(isOn: $preferences.autoPictureInPicture) {
                    Text("Keep videos playing when you switch tabs")
                    Text("The video moves to a floating window")
                }
                Toggle(isOn: $preferences.preloadsTopResult) {
                    Text("Preload the top suggestion")
                    Text("Sites you've visited or bookmarked start loading before you press Return")
                }
            }
        }
    }
}

// MARK: - Bağlantılar

struct LinkSettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var preferences = Preferences.shared
    @ViewState private var draft = ""
    @ViewState private var draftSpace: UUID?

    private struct Rule: Identifiable {
        let site: String
        let spaceID: UUID
        var id: String { site }
    }

    private var rules: [Rule] {
        store.spaces.flatMap { space in (space.linkSites ?? []).map { Rule(site: $0, spaceID: space.id) } }
            .sorted { $0.site < $1.site }
    }

    var body: some View {
        Form {
            SettingsHeader(pane: .links)

            Section {
                Picker("Open links from other apps", selection: $preferences.externalLinkMode) {
                    ForEach(ExternalLinkMode.allCases) { Text($0.name).tag($0) }
                }
            }

            Section {
                ForEach(rules) { rule in
                    HStack {
                        Picker(rule.site, selection: owner(of: rule)) { spaceChoices }
                        Button {
                            withAnimation(BrowserStore.snappy) { store.removeLinkSite(rule.site, from: rule.spaceID) }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .tooltip("Remove \(rule.site)")
                    }
                }
                HStack {
                    TextField("Site", text: $draft, prompt: Text("github.com"))
                        .labelsHidden()
                        .onSubmit(add)
                    Picker("Space", selection: target) { spaceChoices }
                        .labelsHidden()
                        .fixedSize()
                    Button("Add", action: add)
                        .disabled(Space.normalizedSite(draft) == nil)
                }
            } header: {
                Text("Link Routing")
            } footer: {
                Text("Links to these sites always open in the space you choose, subdomains included.")
                    .settingsFooter()
            }
        }
    }

    private var spaceChoices: some View {
        ForEach(store.spaces) { space in
            // Menüde emoji metnin parçası olur; SF Symbol ise simge olarak çizilir.
            if Space.isEmoji(space.icon) {
                Text("\(space.icon) \(space.name)").tag(space.id)
            } else {
                Label(space.name, systemImage: space.icon).tag(space.id)
            }
        }
    }

    /// Seçilen alan bu arada silindiyse geçerli alana düşer.
    private var target: Binding<UUID> {
        Binding(
            get: { draftSpace.flatMap { id in store.spaces.contains { $0.id == id } ? id : nil } ?? store.currentSpaceID },
            set: { draftSpace = $0 }
        )
    }

    private func owner(of rule: Rule) -> Binding<UUID> {
        Binding(get: { rule.spaceID }, set: { store.addLinkSite(rule.site, to: $0) })
    }

    private func add() {
        guard Space.normalizedSite(draft) != nil else { return }
        withAnimation(BrowserStore.snappy) { store.addLinkSite(draft, to: target.wrappedValue) }
        draft = ""
    }
}

// MARK: - Görünüm

struct AppearanceSettings: View {
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        Form {
            SettingsHeader(pane: .appearance)

            Section("Theme") {
                HStack(spacing: 20) {
                    ForEach(AppearanceMode.allCases) { mode in
                        ChoiceTile(title: mode.name, isSelected: preferences.appearance == mode) {
                            preferences.appearance = mode
                        } preview: {
                            switch mode {
                            case .light: MiniBrowser(isDark: false)
                            case .dark: MiniBrowser(isDark: true)
                            case .system:
                                MiniBrowser(isDark: false)
                                    .overlay { MiniBrowser(isDark: true).mask(alignment: .trailing) { HalfMask() } }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            if Theme.usesGlass {
                Section {
                    HStack(spacing: 20) {
                        ForEach(SidebarStyle.allCases) { style in
                            ChoiceTile(title: style.name, isSelected: preferences.sidebarStyle == style) {
                                withAnimation(BrowserStore.spring) { preferences.sidebarStyle = style }
                            } preview: {
                                SidebarPreview(isGlass: style == .glass)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                } header: {
                    Text("Sidebar")
                } footer: {
                    Text("Blended takes on the color of the space. Glass floats above it as a separate panel.")
                        .settingsFooter()
                }
            }
        }
    }
}

private struct HalfMask: View {
    var body: some View {
        GeometryReader { proxy in
            Rectangle().frame(width: proxy.size.width / 2).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// Sistem Ayarları > Görünüm'deki gibi önizlemeli seçenek.
private struct ChoiceTile<Preview: View>: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let preview: () -> Preview

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                preview()
                    .frame(width: 112, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                    }
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                    }
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Mira penceresinin küçük çizimi.
private struct MiniBrowser: View {
    let isDark: Bool

    var body: some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach([1.0, 0.7, 0.85, 0.6], id: \.self) { width in
                    Capsule()
                        .fill((isDark ? Color.white : .black).opacity(0.18))
                        .frame(width: 24 * width, height: 4)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .frame(width: 28)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isDark ? Color(white: 0.13) : .white)
        }
        .padding(6)
        .background(isDark ? Color(red: 0.23, green: 0.24, blue: 0.36) : Color(red: 0.83, green: 0.85, blue: 0.94))
    }
}

private struct SidebarPreview: View {
    let isGlass: Bool

    var body: some View {
        HStack(spacing: 5) {
            Group {
                if isGlass {
                    Color.clear.glassBackground(cornerRadius: 6)
                } else {
                    Color.clear
                }
            }
            .frame(width: 32)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach([1.0, 0.7, 0.85], id: \.self) { width in
                        Capsule().fill(.white.opacity(0.65)).frame(width: 20 * width, height: 4)
                    }
                }
                .padding(6)
            }
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(nsColor: .textBackgroundColor))
        }
        .padding(6)
        .background(LinearGradient(colors: [Color(hex: 0x7479C9), Color(hex: 0xBE6F86)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

// MARK: - Çeviri

struct TranslationSettings: View {
    @ObservedObject private var translator = PageTranslator.shared
    @AppStorage("mira.translate.target") private var target = ""
    @AppStorage("mira.translate.offer") private var offers = true

    private static let languages = ["tr", "en", "de", "fr", "es", "it", "pt", "nl", "pl", "ru", "uk", "ar", "zh", "ja", "ko", "hi", "id", "th", "vi"]

    /// Listede ada göre sıralı: kod sırası (tr, en, de…) kullanıcıya rastgele görünüyordu.
    private var choices: [(code: String, name: String)] {
        Self.languages.map { ($0, PageTranslator.name(of: Locale.Language(identifier: $0))) }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }

    var body: some View {
        Form {
            SettingsHeader(pane: .translation)

            Section {
                Picker("Translate pages into", selection: $target) {
                    Text("Automatic (\(PageTranslator.name(of: PageTranslator.defaultTarget)))").tag("")
                    Divider()
                    ForEach(choices, id: \.code) { Text($0.name).tag($0.code) }
                }
                Toggle("Show the translate button on pages in other languages", isOn: $offers)
            } footer: {
                Text("macOS may ask to download a language the first time you use it.")
                    .settingsFooter()
            }

            Section("Always Translate") {
                if translator.alwaysTranslate.isEmpty {
                    Text("To add a language, turn on “Always translate” in the translation panel.")
                        .foregroundStyle(.secondary)
                }
                ForEach(translator.alwaysTranslate.sorted(), id: \.self) { code in
                    LabeledContent(PageTranslator.name(of: Locale.Language(identifier: code))) {
                        Button("Remove") { withAnimation(BrowserStore.snappy) { translator.setAlwaysTranslate(code, false) } }
                    }
                }
            }
        }
    }
}

// MARK: - Mira AI

struct AISettingsPane: View {
    @ObservedObject private var settings = AISettings.shared

    var body: some View {
        Form {
            SettingsHeader(pane: .ai)

            Section {
                Picker("Provider", selection: $settings.provider) {
                    ForEach(AIProviderKind.allCases) { Text($0.name).tag($0) }
                }
                if settings.provider == .openAI {
                    TextField("Server address", text: $settings.openAIBase, prompt: Text("http://localhost:1234/v1"))
                }
                if !models.isEmpty {
                    Picker("Model", selection: model) {
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                }
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle().fill(status.color).frame(width: 8, height: 8)
                        Text(status.text)
                        if settings.provider != .apple {
                            Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                                .buttonStyle(.borderless)
                                .tooltip("Check again")
                        }
                    }
                }
                if settings.provider == .openAI, !settings.isOpenAIBaseLocal {
                    Label("This address isn't on your Mac or local network. Your questions and the pages you ask about will be sent there.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text(footer).settingsFooter()
            }

            if settings.provider == .ollama, settings.ollamaState == .running, settings.ollamaModels.isEmpty {
                Section {
                    LabeledContent("Download a model in Terminal") {
                        HStack {
                            Text("ollama pull qwen3:4b").monospaced().textSelection(.enabled)
                            ConfirmingButton(title: "Copy", done: "Copied") {
                                NSPasteboard.general.clearContents()
                                return NSPasteboard.general.setString("ollama pull qwen3:4b", forType: .string)
                            }
                        }
                    }
                }
            }

            Section {
                Toggle(isOn: $settings.agentConfirms) {
                    Text("Ask before important steps")
                    Text("Buying, sending, deleting and signing in")
                }
                Stepper(value: $settings.agentMaxSteps, in: 5...40, step: 5) {
                    LabeledContent("Steps per task", value: "\(settings.agentMaxSteps)")
                }
            } header: {
                Text("Agent")
            } footer: {
                Text("The agent clicks and types for you. It never fills in passwords, cards or ID details.")
                    .settingsFooter()
            }
        }
        // Sağlayıcı ya da adres değişince kendiliğinden denetlenir; yazarken her harfte istek atılmaz.
        .task(id: settings.provider.rawValue + settings.openAIBase) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    private func refresh() async {
        switch settings.provider {
        case .apple: break
        case .ollama: await settings.refreshOllama()
        case .openAI: await settings.refreshOpenAI()
        }
    }

    private var models: [String] {
        switch settings.provider {
        case .apple: []
        case .ollama: settings.ollamaModels
        case .openAI: settings.openAIModels
        }
    }

    private var model: Binding<String> {
        settings.provider == .ollama ? $settings.ollamaModel : $settings.openAIModel
    }

    private var status: (color: Color, text: String) {
        switch settings.provider {
        case .apple:
            let status = settings.appleStatus
            return (status.isAvailable ? .green : .orange, status.message)
        case .ollama: return server(settings.ollamaState, isEmpty: settings.ollamaModels.isEmpty)
        case .openAI: return server(settings.openAIState, isEmpty: settings.openAIModels.isEmpty)
        }
    }

    private func server(_ state: AISettings.ServerState, isEmpty: Bool) -> (Color, String) {
        switch state {
        case .running: isEmpty ? (.orange, "No models yet") : (.green, "Ready")
        case .notRunning: (.red, "Not running")
        case .unknown, .checking: (.gray, "Checking…")
        }
    }

    private var footer: String {
        switch settings.provider {
        case .apple: "The model built into macOS. Nothing to set up, and nothing leaves this Mac."
        case .ollama: "Install Ollama from ollama.com and open it. Qwen models work best for the agent. Nothing leaves this Mac."
        case .openAI: "Load a model in LM Studio, then start the server from its Developer tab. Other OpenAI-compatible servers work too."
        }
    }
}

// MARK: - Gizlilik

struct PrivacySettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var preferences = Preferences.shared
    @ViewState private var asksHistory = false
    @ViewState private var asksData = false
    @ViewState private var historyResult: String?
    @ViewState private var dataResult: String?
    @ViewState private var isDeleting = false
    /// Onay bekleyen, daha kısa saklama süresi.
    @ViewState private var pendingDays: Int?

    private static let historyPeriods = [(0, "Forever"), (365, "1 year"), (90, "3 months"), (30, "1 month"), (7, "1 week"), (1, "1 day")]

    private var historyDays: Binding<Int> {
        Binding { preferences.keepsHistoryDays } set: { days in
            // Kısa bir süre seçmek eski kayıtları hemen siler; silinecek bir şey varsa önce sorulur.
            if HistoryStore.shared.count(olderThan: days) > 0 { pendingDays = days } else { preferences.keepsHistoryDays = days }
        }
    }

    private var pendingMessage: String {
        let count = HistoryStore.shared.count(olderThan: pendingDays ?? 0)
        return "\(count) page\(count == 1 ? "" : "s") you haven't visited since then will be deleted now. This can't be undone."
    }

    private func periodName(_ days: Int?) -> String {
        Self.historyPeriods.first { $0.0 == days }?.1 ?? ""
    }

    var body: some View {
        Form {
            SettingsHeader(pane: .privacy)

            Section {
                LabeledContent {
                    Button("Clear…") { asksHistory = true }
                } label: {
                    Text("Browsing history")
                    Text(historyResult ?? "Pages you visited, kept on this Mac")
                }
                Picker(selection: historyDays) {
                    ForEach(Self.historyPeriods, id: \.0) { Text($0.1).tag($0.0) }
                } label: {
                    Text("Keep history for")
                    Text("Older visits are deleted by themselves")
                }
                LabeledContent {
                    if isDeleting {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Delete…", role: .destructive) { asksData = true }
                    }
                } label: {
                    Text("Cookies and website data")
                    Text(dataResult ?? "Deleting these signs you out of every site")
                }
            } footer: {
                Text("Private windows never save history or website data.")
                    .settingsFooter()
            }

            Section {
                Toggle(isOn: $preferences.upgradesToHTTPS) {
                    Text("Use encrypted connections when possible")
                    Text("Opens http links over https first, and falls back if the site doesn't support it")
                }
                Toggle(isOn: $preferences.cleansCopiedLinks) {
                    Text("Remove trackers from copied links")
                    Text("Drops parts like utm_source and fbclid when you copy or share a link")
                }
            }
        }
        .confirmationDialog("Clear browsing history?", isPresented: $asksHistory) {
            Button("Last Hour") { clear(since: Date(timeIntervalSinceNow: -3600), "Cleared the last hour") }
            Button("Today") { clear(since: Calendar.current.startOfDay(for: Date()), "Cleared today") }
            Button("All History", role: .destructive) { clear(since: nil, "History is empty") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert("Delete history older than \(periodName(pendingDays))?",
               isPresented: Binding { pendingDays != nil } set: { if !$0 { pendingDays = nil } }, presenting: pendingDays) { days in
            Button("Delete", role: .destructive) {
                preferences.keepsHistoryDays = days
                HistoryStore.shared.removeExpired()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(pendingMessage)
        }
        .alert("Delete all cookies and website data?", isPresented: $asksData) {
            Button("Delete", role: .destructive) {
                Task {
                    isDeleting = true
                    await WebsiteData.removeAll()
                    isDeleting = false
                    withAnimation(BrowserStore.snappy) { dataResult = "Deleted" }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out of every site in every space. This can't be undone.")
        }
    }

    private func clear(since date: Date?, _ message: String) {
        if let date { HistoryStore.shared.remove(since: date) } else { HistoryStore.shared.clear() }
        withAnimation(BrowserStore.snappy) { historyResult = message }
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

// MARK: - Reklam engelleyici

struct BlockerSettings: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Form {
            SettingsHeader(pane: .blocker)

            Section {
                Toggle("Ad blocker", isOn: Binding(
                    get: { store.isBlockerEnabled },
                    set: { if $0 != store.isBlockerEnabled { store.toggleBlocker() } }
                ))
            }

            Section {
                ForEach(BlockerCategory.allCases) { category in
                    Toggle(isOn: Binding(
                        get: { ContentBlocker.shared.isOn(category) },
                        set: { store.setBlockerCategory(category, $0) }
                    )) {
                        Text(category.name)
                        Text(category.detail)
                    }
                }
            } footer: {
                Text("If a site breaks, turn off the blocker for just that site from the lock icon in the address bar.")
                    .settingsFooter()
            }
            .disabled(!store.isBlockerEnabled)
        }
    }
}

// MARK: - Siteler

struct WebsiteSettings: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared
    @ViewState private var asksReset = false

    var body: some View {
        Form {
            SettingsHeader(pane: .sites)

            Section {
                if permissions.hosts.isEmpty {
                    Text("No sites yet. Change a site's settings from the lock icon in the address bar.")
                        .foregroundStyle(.secondary)
                }
                ForEach(permissions.hosts, id: \.self) { WebsiteRow(host: $0) }
            }

            if permissions.hosts.count > 1 {
                Section {
                    LabeledContent("All websites") {
                        Button("Reset All…", role: .destructive) { asksReset = true }
                    }
                }
            }
        }
        .alert("Reset settings for all websites?", isPresented: $asksReset) {
            Button("Reset", role: .destructive) {
                withAnimation(BrowserStore.snappy) { permissions.removeAll() }
                store.blockerSettingsChanged()
                store.tabs.forEach { $0.webView.pageZoom = 1 }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Permissions, JavaScript, blocker exceptions, pop-ups and zoom return to their defaults.")
        }
    }
}

private struct WebsiteRow: View {
    let host: String
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared
    @ViewState private var isExpanded = false

    private enum Choice: Hashable { case ask, allow, block }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(MediaDevice.rememberable, id: \.self) { device in
                Picker(device.name, selection: choice(for: device)) {
                    Text("Ask").tag(Choice.ask)
                    Text("Allow").tag(Choice.allow)
                    Text("Block").tag(Choice.block)
                }
            }
            Toggle("JavaScript", isOn: Binding(
                get: { permissions.isJavaScriptEnabled(for: host) },
                set: { permissions.setJavaScript($0, for: host) }
            ))
            Toggle("Ad blocker", isOn: Binding(
                get: { permissions.isBlockerEnabled(for: host) },
                set: { permissions.setBlocker($0, for: host); store.blockerSettingsChanged() }
            ))
            Toggle("Pop-ups without a click", isOn: Binding(
                get: { permissions.allowsPopups(for: host) },
                set: { permissions.setPopups($0, for: host) }
            ))
            LabeledContent("Zoom", value: "\(Int((SiteZoom.value(for: host) * 100).rounded()))%")
            LabeledContent("All settings for this site") {
                Button("Reset", role: .destructive, action: reset)
            }
        } label: {
            HStack(spacing: 10) {
                if let url = URL(string: "https://\(host)") { PanelIcon(url: url, name: host, size: 20) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(host)
                    if !summary.isEmpty {
                        Text(summary).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var summary: String {
        var parts = MediaDevice.rememberable.compactMap { device in
            permissions.state(of: device, for: host).map { "\(device.name) \($0 ? "allowed" : "blocked")" }
        }
        if !permissions.isJavaScriptEnabled(for: host) { parts.append("JavaScript off") }
        if !permissions.isBlockerEnabled(for: host) { parts.append("Ad blocker off") }
        if permissions.allowsPopups(for: host) { parts.append("Pop-ups allowed") }
        let zoom = SiteZoom.value(for: host)
        if abs(zoom - 1) > 0.001 { parts.append("Zoom \(Int((zoom * 100).rounded()))%") }
        return parts.joined(separator: ", ")
    }

    private func reset() {
        withAnimation(BrowserStore.snappy) { permissions.remove(host: host) }
        store.blockerSettingsChanged()
        for tab in store.tabs where tab.url?.host().map(SitePermissions.key) == SitePermissions.key(host) {
            tab.webView.pageZoom = 1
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

// MARK: - Eklentiler

struct ExtensionSettings: View {
    @ObservedObject private var extensions = ExtensionManager.shared
    @ObservedObject private var market = ExtensionStore.shared
    @ViewState private var removal: InstalledExtension?

    var body: some View {
        Form {
            SettingsHeader(pane: .extensions)

            if !extensions.installed.isEmpty { Section {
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
                        if let origin = item.origin, market.updates[origin] != nil || market.activities[origin] != nil {
                            ExtensionInstallButton(origin: origin)
                        }
                        if item.context.optionsPageURL != nil {
                            Button("Options") { extensions.openOptions(item) }
                        }
                        Button("Remove…") { removal = item }
                    }
                }
                if extensions.installed.contains(where: { $0.origin != nil }) {
                    LabeledContent("Updates") {
                        if market.isCheckingUpdates {
                            ProgressView().controlSize(.small)
                        } else {
                            HStack {
                                Text(market.updates.isEmpty ? "Up to date" : "\(market.updates.count) available")
                                Button("Check Again") { Task { await market.checkForUpdates() } }
                            }
                        }
                    }
                }
            } header: {
                Text("Installed")
            } }

            ExtensionSearchSection()

            Section("Other Sources") {
                LabeledContent {
                    Button("Open") { extensions.openInMainWindow(ExtensionStore.chromePage) }
                } label: {
                    Text("Chrome Web Store")
                    Text("Open an extension's page and choose Add to Mira")
                }
                LabeledContent {
                    Button("Choose…") { extensions.chooseAndInstall() }
                } label: {
                    Text("From this Mac")
                    Text("A .zip, .crx or .xpi file, or a folder that contains manifest.json")
                }
            }
        }
        .task { await market.checkForUpdates() }
        .alert("Remove “\(removal?.name ?? "")”?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })) {
            Button("Remove", role: .destructive) {
                if let removal { withAnimation(BrowserStore.snappy) { extensions.uninstall(removal) } }
                removal = nil
            }
            Button("Cancel", role: .cancel) { removal = nil }
        } message: {
            Text("The extension and its settings are deleted from Mira.")
        }
    }
}

// MARK: - Hakkında

struct AboutSettings: View {
    @EnvironmentObject private var store: BrowserStore

    private static let website = URL(string: "https://mira-browser.vercel.app")
    private static let source = URL(string: "https://github.com/unitybtw/mira")

    private static func version(of bundle: Bundle?) -> String {
        let info = bundle?.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        return [short, build.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
    }

    private static var system: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text("Mira")
                        .font(.largeTitle.bold())
                    Text("A calm, open-source browser for the Mac.")
                        .foregroundStyle(.secondary)
                    links.padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            Section {
                LabeledContent("Mira", value: Self.version(of: .main))
                LabeledContent("WebKit", value: Self.version(of: Bundle(for: WKWebView.self)))
                LabeledContent("macOS", value: Self.system)
            }
            .textSelection(.enabled)

            Section {
                LabeledContent("Welcome screen") {
                    Button("Show Again") {
                        showMainWindow()
                        withAnimation(.easeOut(duration: 0.4)) { Preferences.shared.hasOnboarded = false }
                    }
                }
            }
        }
    }

    private var links: some View {
        GlassGroup {
            HStack(spacing: 8) {
                GlassActionButton(title: "Website") { open(Self.website) }
                GlassActionButton(title: "Source Code") { open(Self.source) }
            }
        }
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        store.openTab(url: url)
        showMainWindow()
    }

    private func showMainWindow() {
        NSApp.windows.first { $0.identifier?.rawValue == "MiraMain" }?.makeKeyAndOrderFront(nil)
    }
}
