import AppKit
import SwiftUI
import WebKit

/// Sayfada sağ tıklanan şey. Adresler sayfanın kodundan değil WebKit'ten gelir; sayfa başka bir adres gösteremez.
private struct PageMenuTarget {
    var link: URL?
    var image: URL?
    var media: URL?
    var isEditable = false
    var selection = ""
    var isMainFrame = true

    var isPlainPage: Bool { link == nil && image == nil && media == nil && !isEditable && selection.isEmpty }
}

/// WebKit'in sağ tık menüsünü Mira'ya uyarlar: "yeni pencerede aç" yerine sekme, bölünmüş görünüm ve gizli pencere
/// gelir; yazım denetimi, Bak, Hizmetler ve eklentilerin eklediği öğeler olduğu gibi kalır.
@MainActor
enum PageMenu {
    private static let elementInfo = NSSelectorFromString("hitTestResult")

    static func adapt(_ menu: NSMenu, element: NSObject, for tab: BrowserTab) async {
        var target = PageMenuTarget()
        var frame: WKFrameInfo?
        if element.responds(to: elementInfo), let hit = element.value(forKey: "hitTestResult") as? NSObject {
            func read<Value>(_ key: String, _ type: Value.Type) -> Value? {
                hit.responds(to: NSSelectorFromString(key)) ? hit.value(forKey: key) as? Value : nil
            }
            target.link = read("absoluteLinkURL", URL.self)
            target.image = read("absoluteImageURL", URL.self)
            target.media = read("absoluteMediaURL", URL.self)
            target.isEditable = hit.responds(to: NSSelectorFromString("isContentEditable")) && hit.value(forKey: "contentEditable") as? Bool == true
            frame = read("frameInfo", WKFrameInfo.self)
        }
        target.isMainFrame = frame?.isMainFrame ?? true
        // Seçim yokken WebKit "ara" öğesini de koymaz; o zaman sayfaya hiç sorulmaz.
        if menu.items.contains(where: { $0.identifier == Item.searchWeb }) {
            target.selection = await selectedText(in: tab.webView, frame: frame)
        }
        rebuild(menu, target, tab)
    }

    // MARK: - Menü

    private enum Item {
        private static func id(_ name: String) -> NSUserInterfaceItemIdentifier { .init("WKMenuItemIdentifier" + name) }
        static let openLink = id("OpenLink"), openLinkInWindow = id("OpenLinkInNewWindow")
        static let downloadLink = id("DownloadLinkedFile"), copyLink = id("CopyLink")
        static let openImage = id("OpenImageInNewWindow"), downloadImage = id("DownloadImage"), copyImage = id("CopyImage")
        static let openMedia = id("OpenMediaInNewWindow"), openFrame = id("OpenFrameInNewWindow")
        static let searchWeb = id("SearchWeb"), reload = id("Reload")
    }

    private static func rebuild(_ menu: NSMenu, _ target: PageMenuTarget, _ tab: BrowserTab) {
        let proposed = menu.items
        menu.removeAllItems()
        for item in proposed {
            switch item.identifier {
            case Item.openLink, Item.openFrame:
                continue
            case Item.openLinkInWindow:
                target.link.map { openers(for: $0, tab) }?.forEach(menu.addItem)
            case Item.copyLink:
                guard let link = target.link else { menu.addItem(item); continue }
                menu.addItem(MenuAction(title: link.scheme?.lowercased() == "mailto" ? "Copy Email Address" : "Copy Link") { copy(link, tab) })
            case Item.openImage:
                if let image = target.image, isWeb(image) { menu.addItem(opener("Open Image in New Tab", image, tab)) }
            case Item.downloadImage:
                item.title = "Save Image to Downloads"
                menu.addItem(item)
            case Item.copyImage:
                menu.addItem(item)
                if let image = target.image, isWeb(image) {
                    menu.addItem(MenuAction(title: "Copy Image Address") { copy(image, tab) })
                }
            case Item.openMedia:
                if let media = target.media, isWeb(media) { menu.addItem(opener("Open Media in New Tab", media, tab)) }
            case Item.searchWeb:
                guard !target.selection.isEmpty else { continue }
                selectionItems(target, tab).forEach(menu.addItem)
            case Item.reload:
                menu.addItem(item)
                guard target.isPlainPage, tab.displayURL != nil, tab.failure == nil else { continue }
                menu.addItem(.separator())
                pageItems(tab).forEach(menu.addItem)
            case Item.downloadLink:
                // "mailto:" ya da "javascript:" bağlantısının ineceği bir dosya yoktur.
                if let link = target.link, isWeb(link) || ["blob", "data"].contains(link.scheme?.lowercased()) { menu.addItem(item) }
            default:
                menu.addItem(item)
            }
        }
        tidySeparators(menu)
    }

    /// Çıkarılan öğelerden geriye üst üste ya da uçta kalan çizgi kalmaz.
    private static func tidySeparators(_ menu: NSMenu) {
        for (index, item) in menu.items.enumerated().reversed() where item.isSeparatorItem {
            if index == 0 || index == menu.items.count - 1 || menu.items[index - 1].isSeparatorItem { menu.removeItem(at: index) }
        }
    }

    private static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") }

    private static func openers(for link: URL, _ tab: BrowserTab) -> [NSMenuItem] {
        guard let store = tab.store, SiteIdentity.canOpen(link, from: tab.webView.committedURL) else { return [] }
        // Gizli pencereden açılan bağlantı da gizli kalır.
        if tab.isPrivate {
            return [MenuAction(title: "Open Link in New Private Window") { MiniWindows.shared.openPrivate(link, store: store) }]
        }
        var items: [NSMenuItem] = [opener("Open Link in New Tab", link, tab)]
        // Önizleme ve küçük pencere listedeki bir sekme değildir; yanına sayfa açılamaz.
        if store.tabs.contains(where: { $0 === tab }) {
            items.append(MenuAction(title: "Open Link in Split View") { store.openInSplit(link, beside: tab) })
            items.append(MenuAction(title: "Preview Link") { store.openPeek(url: link) })
        }
        if isWeb(link) {
            items.append(MenuAction(title: "Open Link in Private Window") { MiniWindows.shared.openPrivate(link, store: store) })
        }
        return items
    }

    private static func opener(_ title: String, _ url: URL, _ tab: BrowserTab) -> NSMenuItem {
        MenuAction(title: title) { [weak tab] in
            guard let tab, let store = tab.store else { return }
            if tab.isPrivate { MiniWindows.shared.openPrivate(url, store: store); return }
            store.openTab(url: url, after: tab, select: false)
            // Küçük pencereden açılan sekme arkadaki pencerede kalır; görünmeyen bir şey olduğu söylenir.
            if tab.isMini { tab.notify("Opened in the main window", icon: "macwindow") }
        }
    }

    private static func selectionItems(_ target: PageMenuTarget, _ tab: BrowserTab) -> [NSMenuItem] {
        guard let store = tab.store else { return [] }
        let text = target.selection
        let short = text.count > 24 ? text.prefix(24).trimmingCharacters(in: .whitespaces) + "…" : text
        var items: [NSMenuItem] = [MenuAction(title: "Search \(Preferences.shared.searchEngine.name) for “\(short)”") { [weak tab] in
            guard let tab else { return }
            let url = Preferences.shared.searchEngine.url(for: String(text.prefix(300)))
            if tab.isPrivate { MiniWindows.shared.openPrivate(url, store: store); return }
            store.openTab(url: url, after: tab)
            if tab.isMini { store.showMainWindow() }
        }]
        // Yardımcı seçili sekmenin sayfasını ve oradaki seçimi okur.
        if target.isMainFrame, !target.isEditable, store.selectedID == tab.id, !AIAssistant.shared.isBusy {
            items.append(MenuAction(title: "Explain with Mira AI") {
                AIAssistant.shared.includesPage = true
                AIAssistant.shared.show(.chat)
                AIAssistant.shared.send("Explain the text I selected on this page")
            })
        }
        return items
    }

    private static func pageItems(_ tab: BrowserTab) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if !tab.isPrivate, BookmarkStore.shared.isBookmarked(tab.displayURL) == false {
            items.append(MenuAction(title: "Add Bookmark") { [weak tab] in tab?.store?.toggleBookmark(tab) })
        }
        items.append(MenuAction(title: "Save Page As…") { [weak tab] in tab?.savePage() })
        items.append(MenuAction(title: "Take Screenshot…") { [weak tab] in tab?.store?.captureScreenshot(of: tab) })
        items.append(MenuAction(title: "Print…") { [weak tab] in tab?.printPage() })
        items.append(.separator())
        items.append(MenuAction(title: "View Page Source") { [weak tab] in tab?.showSource() })
        return items
    }

    private static func copy(_ url: URL, _ tab: BrowserTab) {
        let isMail = url.scheme?.lowercased() == "mailto"
        let shared = LinkCleaner.forSharing(url)
        // "mailto:ad@ornek.com?subject=…" → "ad@ornek.com"
        let text = isMail ? String(url.absoluteString.dropFirst(7).prefix { $0 != "?" }) : shared.absoluteString
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(isMail ? text.removingPercentEncoding ?? text : text, forType: .string)
        tab.notify(isMail ? "Address copied" : shared == url ? "Link copied" : "Link copied without trackers", icon: "link")
    }

    // MARK: - Seçim

    private static let selectionScript = """
    const field = document.activeElement;
    const isField = field && (field.tagName === 'TEXTAREA' || (field.tagName === 'INPUT' && field.type !== 'password'));
    const text = isField && field.selectionEnd > field.selectionStart
      ? field.value.slice(field.selectionStart, field.selectionEnd) : window.getSelection().toString();
    return text.trim().slice(0, 2000);
    """

    /// Meşgul bir sayfa menüyü bekletemez: yanıt gecikirse menü seçimle ilgili öğeler olmadan açılır.
    private static func selectedText(in webView: WKWebView, frame: WKFrameInfo?) async -> String {
        let text: String? = await withCheckedContinuation { continuation in
            var isDone = false
            let finish: @MainActor (String?) -> Void = { value in
                guard !isDone else { return }
                isDone = true
                continuation.resume(returning: value)
            }
            webView.callAsyncJavaScript(selectionScript, in: frame, in: .defaultClient) { result in
                finish((try? result.get()) as? String)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                finish(nil)
            }
        }
        return (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension BrowserTab {
    /// WebKit menüyü göstermeden önce buraya sorar (Safari'nin de kullandığı iç arayüz); macOS'ta bunun açık bir karşılığı yok.
    @objc(_webView:getContextMenuFromProposedMenu:forElement:userInfo:completionHandler:)
    func contextMenu(
        _ webView: WKWebView,
        proposed menu: NSMenu,
        element: NSObject,
        userInfo: Any?,
        completionHandler: @escaping (NSMenu?) -> Void
    ) {
        Task { @MainActor in
            await PageMenu.adapt(menu, element: element, for: self)
            completionHandler(menu)
        }
    }

    /// Menüden başlatılan indirme (bağlantıyı ya da görseli kaydet) kullanıcının kendi isteğidir; ayrıca sorulmaz.
    @objc(_webView:contextMenuDidCreateDownload:)
    func contextMenuDownload(_ webView: WKWebView, download: WKDownload) {
        DownloadManager.shared.adopt(download)
    }
}
