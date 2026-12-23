import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Yüklü bir web eklentisi.
@MainActor
final class InstalledExtension: Identifiable {
    /// Eklentinin Application Support altındaki klasör adı.
    let id: String
    let context: WKWebExtensionContext
    /// Mağazadan kurulduysa nereden geldiği; elle yüklenenlerde nil.
    let origin: ExtensionOrigin?

    init(id: String, context: WKWebExtensionContext, origin: ExtensionOrigin?) {
        self.id = id
        self.context = context
        self.origin = origin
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
    private static let originsKey = "mira.extensions.origins"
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

    /// Klasör adı → geldiği mağaza.
    private var origins: [String: ExtensionOrigin] {
        get {
            UserDefaults.standard.data(forKey: Self.originsKey)
                .flatMap { try? JSONDecoder().decode([String: ExtensionOrigin].self, from: $0) } ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.originsKey) }
    }

    func installed(from origin: ExtensionOrigin) -> InstalledExtension? {
        installed.first { $0.origin == origin }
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
        let item = InstalledExtension(id: id, context: context, origin: origins[id])
        withAnimation(BrowserStore.snappy) {
            if let index = installed.firstIndex(where: { $0.id == id }) { installed[index] = item } else { installed.append(item) }
        }
    }

    /// Bilgisayardaki bir klasörü ya da eklenti dosyasını seçtirip yükler.
    func chooseAndInstall() {
        let panel = NSOpenPanel()
        panel.title = "Choose extension"
        panel.message = "Choose a .zip, .crx or .xpi file, or a folder containing manifest.json."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder] + ["crx", "xpi"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let source = panel.url else { return }
        Task {
            do {
                if try await install(from: source, origin: nil) {
                    store?.showToast("Added \(installed.last?.name ?? "extension")", icon: "puzzlepiece.extension")
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn't add the extension"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    /// Eklentiyi açar, izinlerini gösterip sorar ve kurar. Aynı mağaza eklentisi zaten kuruluysa verisi korunarak
    /// yeni sürüme geçirilir. Kullanıcı vazgeçerse false döner.
    func install(from source: URL, origin: ExtensionOrigin?) async throws -> Bool {
        let fileManager = FileManager.default
        let staging = folder.appendingPathComponent("new-" + UUID().uuidString, isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }
        try await Task.detached(priority: .userInitiated) {
            let root = try Self.prepareRoot(from: source)
            defer { if let tempDir = root.tempDir { try? FileManager.default.removeItem(at: tempDir) } }
            guard !Self.containsSymlink(in: root.url) else { throw ExtensionError.unsafeArchive }
            try FileManager.default.copyItem(at: root.url, to: staging)
        }.value

        let candidate = try await WKWebExtension(resourceBaseURL: staging)
        let existing = origin.flatMap(installed(from:))
        if let existing {
            // Yeni sürüm yeni bir şey istemiyorsa yeniden sorulmaz.
            let old = existing.context.webExtension
            let asksMore = !candidate.requestedPermissions.isSubset(of: old.requestedPermissions)
                || !candidate.allRequestedMatchPatterns.isSubset(of: old.allRequestedMatchPatterns)
            if asksMore, !confirmInstall(candidate, manifestIn: staging, isUpdate: true) { return false }
        } else if !confirmInstall(candidate, manifestIn: staging, isUpdate: false) {
            return false
        }

        let id = existing?.id ?? UUID().uuidString
        let destination = folder.appendingPathComponent(id, isDirectory: true)
        let backup = folder.appendingPathComponent("old-" + id, isDirectory: true)
        if let existing {
            try? controller.unload(existing.context)
            try? fileManager.removeItem(at: backup)
            try fileManager.moveItem(at: destination, to: backup)
        }
        do {
            try fileManager.moveItem(at: staging, to: destination)
            if let origin { origins[id] = origin }
            // WebKit dosyaları klasörden okur; kalıcı yerinden yeniden açılır.
            try activate(try await WKWebExtension(resourceBaseURL: destination), id: id)
        } catch {
            try? fileManager.removeItem(at: destination)
            if existing != nil {
                // Yeni sürüm açılmadı: eskisi yerine konur.
                try? fileManager.moveItem(at: backup, to: destination)
                if let old = try? await WKWebExtension(resourceBaseURL: destination) { try? activate(old, id: id) }
            } else {
                origins[id] = nil
            }
            throw error
        }
        try? fileManager.removeItem(at: backup)
        if existing == nil {
            UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []) + [id], forKey: Self.defaultsKey)
        }
        return true
    }

    /// manifest.json'ın bulunduğu klasörü döndürür; .zip ise önce güvenli olduğu doğrulanıp geçici klasöre açılır.
    private nonisolated static func prepareRoot(from source: URL) throws -> (url: URL, tempDir: URL?) {
        let fileManager = FileManager.default
        var base = source
        var tempDir: URL?
        let kind = source.pathExtension.lowercased()
        if ["zip", "xpi", "crx"].contains(kind) {
            let temp = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
            tempDir = temp
            var archive = source
            do {
                if kind == "crx" {
                    archive = temp.appendingPathComponent("extension.zip")
                    try zipPart(ofCRX: source).write(to: archive)
                }
                // Zip Slip ve sembolik bağlantı saldırılarını çıkarmadan önce arşiv tablosundan denetle.
                try validateZipArchive(at: archive)
            } catch {
                try? fileManager.removeItem(at: temp)
                throw error
            }
            let extracted = temp.appendingPathComponent("x", isDirectory: true)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", archive.path, extracted.path]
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
        let children = (try? fileManager.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
        if let inner = children.first(where: {
            ((try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true)
                && fileManager.fileExists(atPath: $0.appendingPathComponent("manifest.json").path)
        }) {
            return (inner, tempDir)
        }
        if let tempDir { try? fileManager.removeItem(at: tempDir) }
        throw ExtensionError.missingManifest
    }

    /// .crx dosyası, başına imza bölümü eklenmiş bir .zip'tir: "Cr24", sürüm (3), imza bölümünün uzunluğu, imza, zip.
    private nonisolated static func zipPart(ofCRX source: URL) throws -> Data {
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        func number(at offset: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[data.startIndex + offset + $1]) << (8 * $1) } }
        guard data.count > 12, data.prefix(4) == Data("Cr24".utf8), number(at: 4) == 3 else { throw ExtensionError.unreadableArchive }
        let start = 12 + number(at: 8)
        guard start < data.count else { throw ExtensionError.unreadableArchive }
        return data.dropFirst(start)
    }

    /// Çıkarmadan önce .zip arşivindeki tüm yolları ve dosya modlarını denetler: `..`, mutlak yol veya symlink varsa reddeder.
    private nonisolated static func validateZipArchive(at source: URL) throws {
        let inspect = Process()
        let pipe = Pipe()
        inspect.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        inspect.arguments = ["-l", source.path]
        inspect.standardOutput = pipe
        inspect.standardError = FileHandle.nullDevice
        try inspect.run()
        let outputData = pipe.fileHandleForReading.readDataToEndOfFile()
        inspect.waitUntilExit()
        guard inspect.terminationStatus == 0 else { throw ExtensionError.unreadableArchive }
        // İlk iki satır arşivin özeti, son satır toplamdır; aradakilerin her biri bir dosyadır. Tanınmayan bir satır
        // atlanmaz, arşiv reddedilir: atlanan satır denetlenmemiş bir yol demektir.
        let lines = String(decoding: outputData, as: UTF8.self).split(separator: "\n")
        guard lines.count > 3, let count = lines[1].split(separator: " ").last.flatMap({ Int($0) }),
              count == lines.count - 3 else { throw ExtensionError.unreadableArchive }
        var totalSize = 0.0
        for line in lines[2..<(lines.count - 1)] {
            // "-rw-r--r--  2.0 unx  100 b-  100 stor 80-Jan-01 00:00 yol". Dosya türü yazılmamış girdiler "?" ile başlar.
            let parts = line.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: true)
            guard parts.count == 10, let size = Double(parts[3]) else { throw ExtensionError.unreadableArchive }
            guard let kind = line.first, "-?d".contains(kind) else { throw ExtensionError.unsafeArchive }
            // Küçük görünüp diski dolduracak kadar açılan arşivler reddedilir.
            totalSize += size
            guard totalSize < 1_000_000_000 else { throw ExtensionError.tooLarge }
            let path = parts[9]
            if path.hasPrefix("/") || path.split(whereSeparator: { "/\\".contains($0) }).contains("..") {
                throw ExtensionError.unsafeArchive
            }
        }
    }

    /// Kök klasörün kendisi dahil eklenti ağacında sembolik bağlantı olup olmadığını denetler.
    private nonisolated static func containsSymlink(in directory: URL) -> Bool {
        if (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            return true
        }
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

    /// İzinlerin düz dildeki karşılığı. Kullanıcıyı ilgilendirmeyen teknik izinler (storage, alarms…) yazılmaz.
    private static let permissionText: [(String, String)] = [
        ("tabs", "See the addresses and titles of your tabs"),
        ("webNavigation", "See which pages you visit"),
        ("webRequest", "See the requests pages make"),
        ("cookies", "Read and change cookies"),
        ("declarativeNetRequest", "Block content on pages"),
        ("clipboardWrite", "Copy to the clipboard"),
        ("nativeMessaging", "Talk to other apps on this Mac"),
    ]

    private func confirmInstall(_ webExtension: WKWebExtension, manifestIn folder: URL, isUpdate: Bool) -> Bool {
        let name = webExtension.displayName ?? "this extension"
        let alert = NSAlert()
        alert.messageText = isUpdate ? "The new version of “\(name)” asks for more access" : "Add “\(name)” to Mira?"
        if let icon = webExtension.icon(for: CGSize(width: 64, height: 64)) { alert.icon = icon }
        var lines: [String] = []
        let hosts = webExtension.allRequestedMatchPatterns.map(\.description).sorted()
        if hosts.contains(where: { $0.contains("<all_urls>") || $0.contains("://*/") }) {
            lines.append("• Read and change your data on all websites")
        } else if !hosts.isEmpty {
            lines.append("• Read and change your data on " + hosts.prefix(4).joined(separator: ", ")
                + (hosts.count > 4 ? " and \(hosts.count - 4) more" : ""))
        }
        let permissions = Set(webExtension.requestedPermissions.map(\.rawValue))
        lines += Self.permissionText.filter { permissions.contains($0.0) }.map { "• " + $0.1 }
        var text = lines.isEmpty ? "It doesn't ask for special access." : "It can:\n" + lines.joined(separator: "\n")
        let missing = Self.manifestPermissions(in: folder).intersection(ExtensionStore.unsupportedPermissions).sorted()
        if !missing.isEmpty {
            text += "\n\nSome of its features may not work: Mira doesn't support \(missing.joined(separator: ", "))."
        }
        alert.informativeText = text
        alert.addButton(withTitle: isUpdate ? "Update" : "Add")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// WebKit tanımadığı izinleri listeden atar; neyin eksik kalacağını söylemek için manifest doğrudan okunur.
    private static func manifestPermissions(in folder: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any] else { return [] }
        return Set((manifest["permissions"] as? [Any] ?? []).compactMap { $0 as? String })
    }

    func uninstall(_ item: InstalledExtension) {
        installed.removeAll { $0.id == item.id }
        origins[item.id] = nil
        if let origin = item.origin { ExtensionStore.shared.forget(origin) }
        let ids = (UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []).filter { $0 != item.id }
        UserDefaults.standard.set(ids, forKey: Self.defaultsKey)
        Task {
            // Eklentinin sakladığı veriler de silinir; yoksa kaldırılan eklentinin ayarları diskte kalırdı.
            let types = WKWebExtensionController.allExtensionDataTypes
            let record = await controller.dataRecord(ofTypes: types, for: item.context)
            try? controller.unload(item.context)
            if let record { await controller.removeData(ofTypes: types, from: [record]) }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.id, isDirectory: true))
        }
    }

    /// Sayfayı ana pencerede yeni sekmede açar (Ayarlar'dan mağazaya gitmek için).
    func openInMainWindow(_ url: URL) {
        store?.openTab(url: url)
        NSApp.windows.first { $0.identifier?.rawValue == "MiraMain" }?.makeKeyAndOrderFront(nil)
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
        case missingManifest, unreadableArchive, unsafeArchive, tooLarge

        var errorDescription: String? {
            switch self {
            case .missingManifest: "No manifest.json found at the chosen location."
            case .unreadableArchive: "Couldn't open the archive."
            case .unsafeArchive: "This extension contains unsafe file paths and can't be loaded."
            case .tooLarge: "This extension is too large."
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
        // Eklenti yerel dosya açtıramaz (Safari ve Chrome'daki gibi).
        if let url = configuration.url, !SiteIdentity.canExtensionOpen(url) {
            completionHandler(nil, URLError(.unsupportedURL))
            return
        }
        let tab = store.openTab(url: configuration.url, select: configuration.shouldBeActive)
        completionHandler(tab, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openNewWindowUsing configuration: WKWebExtension.WindowConfiguration,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping ((any WKWebExtensionWindow)?, (any Error)?) -> Void
    ) {
        guard let store else { completionHandler(nil, nil); return }
        let urls = configuration.tabURLs.filter(SiteIdentity.canExtensionOpen)
        if configuration.shouldBePrivate {
            if urls.isEmpty {
                MiniWindows.shared.openPrivate(nil, store: store)
            } else {
                for url in urls { MiniWindows.shared.openPrivate(url, store: store) }
            }
            completionHandler(nil, nil)
            return
        }
        for url in urls { store.openTab(url: url) }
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
