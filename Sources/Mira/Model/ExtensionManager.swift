import AppKit
import UniformTypeIdentifiers
import WebKit

/// Yüklü bir web eklentisi.
@MainActor
final class InstalledExtension: Identifiable {
    /// Eklentinin Application Support altındaki klasör adı.
    let id: String
    let context: WKWebExtensionContext

    init(id: String, context: WKWebExtensionContext) {
        self.id = id
        self.context = context
    }

    var name: String { context.webExtension.displayName ?? id }

    var subtitle: String {
        let version = context.webExtension.displayVersion.map { "Version \($0)" }
        return [version, context.webExtension.displayDescription].compactMap { $0 }.joined(separator: " · ")
    }

    func icon(size: CGFloat) -> NSImage? {
        context.webExtension.icon(for: CGSize(width: size, height: size))
    }
}

/// WebExtension (Chrome/Firefox/Safari biçimi) eklentilerini yükler, saklar ve sekmelere bağlar.
@MainActor
final class ExtensionManager: NSObject, ObservableObject {
    static let shared = ExtensionManager()

    let controller: WKWebExtensionController
    let window = ExtensionWindow()
    @Published private(set) var installed: [InstalledExtension] = []
    /// Eklenti açılır penceresinin bağlanacağı görünüm (kenar çubuğundaki eklenti düğmesi).
    weak var popupAnchor: NSView?
    weak var store: BrowserStore? {
        didSet { window.store = store }
    }

    private static let defaultsKey = "mira.extensions"
    private let folder: URL

    override init() {
        controller = WKWebExtensionController(configuration: .default())
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira/Extensions", isDirectory: true)
        super.init()
        controller.delegate = self
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: - Yükleme

    func loadInstalled() {
        let ids = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []
        Task {
            for id in ids {
                do {
                    let webExtension = try await WKWebExtension(resourceBaseURL: folder.appendingPathComponent(id, isDirectory: true))
                    try activate(webExtension, id: id)
                } catch {
                    NSLog("Couldn't load extension (\(id)): \(error.localizedDescription)")
                }
            }
        }
    }

    private func activate(_ webExtension: WKWebExtension, id: String) throws {
        let context = WKWebExtensionContext(for: webExtension)
        context.uniqueIdentifier = id
        context.isInspectable = true
        // Kullanıcı yüklerken izinleri onayladı.
        for permission in webExtension.requestedPermissions {
            context.setPermissionStatus(.grantedExplicitly, for: permission)
        }
        for pattern in webExtension.allRequestedMatchPatterns {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
        try controller.load(context)
        installed.append(InstalledExtension(id: id, context: context))
    }

    /// Klasör ya da .zip seçtirip eklentiyi yükler.
    func chooseAndInstall() {
        let panel = NSOpenPanel()
        panel.title = "Choose extension"
        panel.message = "Choose an extension folder containing manifest.json, or a .zip file."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let source = panel.url else { return }
        Task { await install(from: source) }
    }

    func install(from source: URL) async {
        let fileManager = FileManager.default
        let id = UUID().uuidString
        let destination = folder.appendingPathComponent(id, isDirectory: true)
        do {
            let root = try prepareRoot(from: source)
            defer {
                if let tempDir = root.tempDir { try? fileManager.removeItem(at: tempDir) }
            }
            guard !containsSymlink(in: root.url) else { throw ExtensionError.unsafeArchive }
            try fileManager.copyItem(at: root.url, to: destination)

            let webExtension = try await WKWebExtension(resourceBaseURL: destination)
            guard confirmInstall(webExtension) else {
                try? fileManager.removeItem(at: destination)
                return
            }
            try activate(webExtension, id: id)
            var ids = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []
            ids.append(id)
            UserDefaults.standard.set(ids, forKey: Self.defaultsKey)
            store?.showToast("Loaded \(webExtension.displayName ?? "extension")", icon: "puzzlepiece.extension")
        } catch {
            try? fileManager.removeItem(at: destination)
            let alert = NSAlert()
            alert.messageText = "Couldn't load extension"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// manifest.json'ın bulunduğu klasörü döndürür; .zip ise önce geçici bir klasöre açar.
    private func prepareRoot(from source: URL) throws -> (url: URL, tempDir: URL?) {
        let fileManager = FileManager.default
        var base = source
        var tempDir: URL?
        if source.pathExtension.lowercased() == "zip" {
            let temp = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
            tempDir = temp
            let extracted = temp.appendingPathComponent("x", isDirectory: true)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", source.path, extracted.path]
            do {
                try unzip.run()
                unzip.waitUntilExit()
            } catch {
                try? fileManager.removeItem(at: temp)
                throw error
            }
            guard unzip.terminationStatus == 0 else {
                try? fileManager.removeItem(at: temp)
                throw ExtensionError.unreadableArchive
            }
            base = extracted
        }
        if fileManager.fileExists(atPath: base.appendingPathComponent("manifest.json").path) {
            return (base, tempDir)
        }
        // Arşivlerde eklenti çoğu zaman tek bir alt klasörün içinde olur.
        let children = (try? fileManager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        if let inner = children.first(where: { fileManager.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }) {
            return (inner, tempDir)
        }
        if let tempDir { try? fileManager.removeItem(at: tempDir) }
        throw ExtensionError.missingManifest
    }

    /// Eklenti klasörü veya arşivinde dışarıya işaret edebilecek sembolik bağlantı olup olmadığını denetler.
    private func containsSymlink(in directory: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: []
        ) else { return true }
        for case let url as URL in enumerator {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                return true
            }
        }
        return false
    }

    private func confirmInstall(_ webExtension: WKWebExtension) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Load “\(webExtension.displayName ?? "extension")”?"
        var lines: [String] = []
        let hosts = webExtension.allRequestedMatchPatterns.map(\.description).sorted()
        if hosts.contains(where: { $0.contains("<all_urls>") || $0.hasPrefix("*://*/") }) {
            lines.append("• Can read and change your data on all websites.")
        } else if !hosts.isEmpty {
            lines.append("• Runs on: " + hosts.prefix(6).joined(separator: ", ") + (hosts.count > 6 ? "…" : ""))
        }
        let permissions = webExtension.requestedPermissions.map(\.rawValue).sorted()
        if !permissions.isEmpty {
            lines.append("• Permissions: " + permissions.joined(separator: ", "))
        }
        if !webExtension.errors.isEmpty {
            lines.append("\nNote: Some features of this extension may not be supported.")
        }
        alert.informativeText = lines.isEmpty ? "This extension doesn't ask for special permissions." : lines.joined(separator: "\n")
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func uninstall(_ item: InstalledExtension) {
        try? controller.unload(item.context)
        installed.removeAll { $0.id == item.id }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.id, isDirectory: true))
        let ids = (UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []).filter { $0 != item.id }
        UserDefaults.standard.set(ids, forKey: Self.defaultsKey)
        store?.showToast("Removed \(item.name)", icon: "trash")
    }

    func openOptions(_ item: InstalledExtension) {
        guard let url = item.context.optionsPageURL else { return }
        store?.openTab(url: url)
        NSApp.activate()
    }

    /// Eklentinin düğmesine basılmış gibi davranır (açılır penceresi varsa gösterilir).
    func performAction(_ item: InstalledExtension) {
        item.context.performAction(for: store?.selectedTab)
    }

    func action(for item: InstalledExtension) -> WKWebExtension.Action? {
        item.context.action(for: store?.selectedTab)
    }

    // MARK: - Sekme olayları

    func didOpen(_ tab: BrowserTab) { controller.didOpenTab(tab) }
    func didClose(_ tab: BrowserTab) { controller.didCloseTab(tab) }
    func didActivate(_ tab: BrowserTab, previous: BrowserTab?) {
        controller.didActivateTab(tab, previousActiveTab: previous)
    }
    func didChange(_ tab: BrowserTab, _ properties: WKWebExtension.TabChangedProperties) {
        controller.didChangeTabProperties(properties, for: tab)
    }

    private enum ExtensionError: LocalizedError {
        case missingManifest, unreadableArchive, unsafeArchive

        var errorDescription: String? {
            switch self {
            case .missingManifest: "No manifest.json found at the chosen location."
            case .unreadableArchive: "Couldn't open the archive."
            case .unsafeArchive: "This extension contains symbolic links and can't be loaded."
            }
        }
    }
}

// MARK: - WKWebExtensionControllerDelegate

extension ExtensionManager: WKWebExtensionControllerDelegate {
    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        store == nil ? [] : [window]
    }

    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        store == nil ? nil : window
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openNewTabUsing configuration: WKWebExtension.TabConfiguration,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void
    ) {
        guard let store else { completionHandler(nil, nil); return }
        let tab = store.openTab(url: configuration.url, select: configuration.shouldBeActive)
        completionHandler(tab, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openNewWindowUsing configuration: WKWebExtension.WindowConfiguration,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping ((any WKWebExtensionWindow)?, (any Error)?) -> Void
    ) {
        // Tek pencereli tarayıcı: istenen adresler sekme olarak açılır.
        guard let store else { completionHandler(nil, nil); return }
        for url in configuration.tabURLs { store.openTab(url: url) }
        completionHandler(window, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openOptionsPageFor extensionContext: WKWebExtensionContext,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        if let url = extensionContext.optionsPageURL { store?.openTab(url: url) }
        completionHandler(nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissions permissions: Set<WKWebExtension.Permission>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void
    ) {
        let list = permissions.map(\.rawValue).sorted().joined(separator: ", ")
        let allowed = askPermission(extensionContext, detail: "Requests additional permissions: \(list)")
        completionHandler(allowed ? permissions : [], nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionToAccess urls: Set<URL>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<URL>, Date?) -> Void
    ) {
        let hosts = Set(urls.compactMap { $0.host() }).sorted().joined(separator: ", ")
        let allowed = askPermission(extensionContext, detail: "Wants access to: \(hosts)")
        completionHandler(allowed ? urls : [], nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void
    ) {
        let list = matchPatterns.map(\.description).sorted().joined(separator: ", ")
        let allowed = askPermission(extensionContext, detail: "Wants access to: \(list)")
        completionHandler(allowed ? matchPatterns : [], nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        didUpdate action: WKWebExtension.Action,
        forExtensionContext context: WKWebExtensionContext
    ) {
        objectWillChange.send()
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        presentActionPopup action: WKWebExtension.Action,
        for context: WKWebExtensionContext,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        guard let popover = action.popupPopover else { completionHandler(nil); return }
        if let anchor = popupAnchor, anchor.window != nil {
            // Düğmenin altında açılsın (görünümün koordinat yönüne göre).
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        } else if let content = NSApp.mainWindow?.contentView ?? NSApp.windows.first?.contentView {
            let y = content.isFlipped ? 48 : content.bounds.height - 48
            popover.show(relativeTo: CGRect(x: 40, y: y, width: 1, height: 1), of: content, preferredEdge: .maxX)
        }
        completionHandler(nil)
    }

    private func askPermission(_ context: WKWebExtensionContext, detail: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "“\(context.webExtension.displayName ?? "extension")” requests permission"
        alert.informativeText = detail
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Deny")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

// MARK: - Pencere

/// Eklentilere Mira'nın tek penceresini tanıtır.
@MainActor
final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    weak var store: BrowserStore?

    private var nsWindow: NSWindow? { NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain } }

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        store?.orderedTabs ?? []
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        store?.selectedTab
    }

    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }

    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState {
        guard let nsWindow else { return .normal }
        if nsWindow.styleMask.contains(.fullScreen) { return .fullscreen }
        if nsWindow.isMiniaturized { return .minimized }
        return .normal
    }

    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }

    func frame(for context: WKWebExtensionContext) -> CGRect { nsWindow?.frame ?? .null }

    func screenFrame(for context: WKWebExtensionContext) -> CGRect { nsWindow?.screen?.frame ?? .null }

    func focus(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        nsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        completionHandler(nil)
    }
}
