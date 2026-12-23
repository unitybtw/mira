import SwiftUI

/// Ayarlar'ı uygulamanın her yerinden açar. Pencere açma eylemi yalnızca SwiftUI ortamında bulunduğundan
/// ContentView açılırken `@Environment(\.openWindow)` buraya bağlanır.
@MainActor
final class SettingsOpener {
    static let shared = SettingsOpener()
    static let windowID = "settings"
    var openAction: OpenWindowAction?

    func open(pane: String? = nil) {
        if let pane { UserDefaults.standard.set(pane, forKey: SettingsPane.storageKey) }
        NSApp.activate()
        openAction?(id: Self.windowID)
    }
}

// MARK: - Bölümler

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, tabs, links, appearance, translation, ai, privacy, passwords, blocker, sites, extensions, about

    static let storageKey = "mira.settings.pane"

    static let groups: [[SettingsPane]] = [
        [.general, .tabs, .links, .appearance],
        [.ai, .translation],
        [.privacy, .passwords, .blocker, .sites],
        [.extensions, .about],
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .tabs: "Tabs"
        case .links: "Links"
        case .appearance: "Appearance"
        case .translation: "Translation"
        case .ai: "Mira AI"
        case .privacy: "Privacy"
        case .passwords: "Passwords"
        case .blocker: "Ad Blocker"
        case .sites: "Websites"
        case .extensions: "Extensions"
        case .about: "About"
        }
    }

    /// Bölümün başındaki kartta görünen tek cümle.
    var summary: String {
        switch self {
        case .general: "Choose your default browser and search engine, and bring your things over from another browser."
        case .tabs: "Decide when unused tabs sleep or move to the archive, and how videos keep playing."
        case .links: "Choose where links from other apps open, and which sites belong to which space."
        case .appearance: "Pick a light or dark look and a sidebar style."
        case .translation: "Translate pages on this Mac. Page text is never sent to a server."
        case .ai: "Choose the model that answers questions and runs the agent."
        case .privacy: "Manage the history and website data stored on this Mac."
        case .passwords: "Saved passwords are encrypted on this Mac and opened with Touch ID."
        case .blocker: "Block ads, trackers and cookie banners on every site."
        case .sites: "Review the sites where you changed permissions, zoom or blocking."
        case .extensions: "Add extensions made for Firefox and Chrome."
        case .about: ""
        }
    }

    /// Bölümdeki ayarların adları; arama bunları bulur ve sonuçta gösterir.
    var settings: [String] {
        switch self {
        case .general: ["Default browser", "Search engine", "Search suggestions", "Search shortcuts", "Import from Arc", "Import bookmarks"]
        case .tabs: ["Archive unused tabs", "Put unused tabs to sleep", "Picture in Picture", "Preload the top suggestion"]
        case .links: ["Open links from other apps", "Link routing"]
        case .appearance: ["Light and dark mode", "Sidebar style"]
        case .translation: ["Translation language", "Translate button", "Always translated languages"]
        case .ai: ["Model provider", "Apple Intelligence", "Ollama", "LM Studio", "Agent confirmations", "Agent steps"]
        case .privacy: ["Clear history", "Delete cookies and website data", "Encrypted connections (HTTPS)", "Remove trackers from links"]
        case .passwords: ["Offer to save passwords", "Saved passwords", "Import passwords", "Never saved sites"]
        case .blocker: ["Block ads", "Block trackers", "Hide cookie banners", "Skip YouTube ads"]
        case .sites: ["Camera", "Microphone", "Location", "Automatic downloads", "Pop-ups", "JavaScript", "Zoom", "Reset website settings"]
        case .extensions: ["Get extensions", "Installed extensions", "Update extensions", "Load from this Mac"]
        case .about: ["Version", "Source code", "Welcome screen"]
        }
    }

    /// Adlarda geçmeyen ama aranabilecek kelimeler.
    private var keywords: String {
        switch self {
        case .general: "google duckduckgo bing brave ecosia chrome edge safari"
        case .tabs: "memory ram video pip preloading"
        case .links: "mini window peek spaces mail messages"
        case .appearance: "theme glass color"
        case .translation: "languages"
        case .ai: "artificial intelligence chat server"
        case .privacy: "private sign out"
        case .passwords: "touch id keychain csv login lock"
        case .blocker: "adblock shield"
        case .sites: "permissions site settings"
        case .extensions: "add-on plugin chrome web store firefox"
        case .about: "github update macos webkit"
        }
    }

    var icon: String {
        switch self {
        case .general: "gearshape.fill"
        case .tabs: "square.on.square.fill"
        case .links: "link"
        case .appearance: "circle.lefthalf.filled"
        case .translation: "translate"
        case .ai: "sparkles"
        case .privacy: "hand.raised.fill"
        case .passwords: "key.fill"
        case .blocker: "shield.lefthalf.filled"
        case .sites: "globe"
        case .extensions: "puzzlepiece.extension.fill"
        case .about: "info"
        }
    }

    /// Sistem Ayarları'ndaki gibi Apple'ın sistem renkleri; açık/koyu görünüme kendiliğinden uyar.
    var color: Color {
        switch self {
        case .general, .about: .gray
        case .tabs, .privacy, .sites: .blue
        case .links: .teal
        case .appearance: .indigo
        case .translation: .cyan
        case .ai: Theme.miraRose
        case .passwords: .orange
        case .blocker: .green
        case .extensions: .purple
        }
    }

    /// Aranan metne uyan ayarlar; bölümün kendisi uyuyorsa boş liste, hiç uymuyorsa nil.
    func matches(_ text: String) -> [String]? {
        let found = settings.filter { $0.localizedCaseInsensitiveContains(text) }
        if !found.isEmpty { return found }
        return (title + " " + keywords).localizedCaseInsensitiveContains(text) ? [] : nil
    }
}

// MARK: - Pencere

/// ⌘, ile açılan Ayarlar. Bilerek yalnızca Apple'ın kendi bileşenleriyle kuruludur: `NavigationSplitView`, `List`,
/// `searchable`, araç çubuğu ve gruplu `Form`. macOS 26 bunlara Liquid Glass'ı kendisi verir (yüzen kenar çubuğu,
/// cam gezinme düğmeleri, kaydırırken başlığın altında eriyen içerik); eski sürümlerde kendi görünümlerine dönerler.
struct SettingsView: View {
    @AppStorage(SettingsPane.storageKey) private var paneID = SettingsPane.general.rawValue
    @ViewState private var query = ""
    /// Geri/ileri düğmeleri için gezilen bölümler.
    @ViewState private var visited: [SettingsPane] = []
    @ViewState private var position = 0

    private var pane: SettingsPane { SettingsPane(rawValue: paneID) ?? .general }

    var body: some View {
        NavigationSplitView {
            sidebar
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
        } detail: {
            detail
                .navigationTitle(pane.title)
                .toolbar {
                    ToolbarItemGroup(placement: .navigation) {
                        Button { go(-1) } label: { Label("Back", systemImage: "chevron.backward") }
                            .disabled(position <= 0)
                            .tooltip("Back")
                        Button { go(1) } label: { Label("Forward", systemImage: "chevron.forward") }
                            .disabled(position >= visited.count - 1)
                            .tooltip("Forward")
                    }
                }
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 480, idealHeight: 640)
        .onAppear { if visited.isEmpty { visited = [pane] } }
        // Bölüm başka yerden de seçilebilir (⌥⌘K doğrudan Şifreler'i açar); geçmiş burada tek yerden tutulur.
        .onChange(of: paneID) {
            guard visited.indices.contains(position), visited[position] != pane else { return }
            visited = Array(visited.prefix(position + 1)) + [pane]
            position = visited.count - 1
        }
    }

    private func go(_ offset: Int) {
        let target = position + offset
        guard visited.indices.contains(target) else { return }
        position = target
        paneID = visited[target].rawValue
    }

    // MARK: Kenar çubuğu

    private var search: String { query.trimmingCharacters(in: .whitespaces) }

    private var results: [(pane: SettingsPane, settings: [String])] {
        SettingsPane.groups.joined().compactMap { pane in pane.matches(search).map { (pane, $0) } }
    }

    private var sidebar: some View {
        List(selection: Binding<SettingsPane?>(get: { pane }, set: { if let next = $0 { paneID = next.rawValue } })) {
            if search.isEmpty {
                ForEach(SettingsPane.groups, id: \.self) { group in
                    Section {
                        ForEach(group) { item in row(item).tag(item) }
                    }
                }
            } else {
                ForEach(results, id: \.pane) { result in
                    row(result.pane, matches: result.settings).tag(result.pane)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $query, placement: .sidebar, prompt: "Search")
        .overlay {
            if !search.isEmpty, results.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .onSubmit(of: .search) {
            if let first = results.first { paneID = first.pane.rawValue }
        }
    }

    private func row(_ item: SettingsPane, matches: [String] = []) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                if !matches.isEmpty {
                    Text(matches.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        } icon: {
            SettingsIcon(pane: item, size: 20)
        }
    }

    // MARK: Ayrıntı

    @ViewBuilder
    private var detail: some View {
        Group {
            switch pane {
            case .general: GeneralSettings()
            case .tabs: TabSettings()
            case .links: LinkSettings()
            case .appearance: AppearanceSettings()
            case .translation: TranslationSettings()
            case .ai: AISettingsPane()
            case .privacy: PrivacySettings()
            case .passwords: PasswordSettings()
            case .blocker: BlockerSettings()
            case .sites: WebsiteSettings()
            case .extensions: ExtensionSettings()
            case .about: AboutSettings()
            }
        }
        .formStyle(.grouped)
        // Bölüm değişince sayfa baştan açılsın; önceki bölümün kaydırma yeri kalmasın.
        .id(pane)
    }
}

// MARK: - Ortak parçalar

/// Sistem Ayarları'ndaki renkli kare simge.
struct SettingsIcon: View {
    let pane: SettingsPane
    let size: CGFloat

    var body: some View {
        Image(systemName: pane.icon)
            .font(.system(size: size * 0.54, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(pane.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Bölümün başındaki tanıtım kartı.
struct SettingsHeader: View {
    let pane: SettingsPane

    var body: some View {
        Section {
            VStack(spacing: 8) {
                SettingsIcon(pane: pane, size: 52)
                Text(pane.title)
                    .font(.title2.bold())
                Text(pane.summary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 380)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

/// İşi bitince kısa süre "Cleared ✓" gibi bir onay gösteren düğme. Ana penceredeki bildirimler Ayarlar'ın
/// arkasında kaldığından sonuç burada, basılan yerde gösterilir.
struct ConfirmingButton: View {
    let title: String
    let done: String
    /// İş yapılmadıysa (vazgeçildi) false döner.
    let action: () async -> Bool
    @ViewState private var isDone = false
    @ViewState private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            Task { @MainActor in
                guard await action() else { return }
                withAnimation(BrowserStore.snappy) { isDone = true }
                resetTask?.cancel()
                resetTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    withAnimation(BrowserStore.snappy) { isDone = false }
                }
            }
        } label: {
            if isDone { Label(done, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

extension View {
    /// Bölüm altındaki açıklama: Sistem Ayarları'ndaki gibi sola hizalı, küçük ve soluk.
    func settingsFooter() -> some View {
        font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
