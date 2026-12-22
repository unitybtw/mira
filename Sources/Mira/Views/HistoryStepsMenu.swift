import AppKit
import SwiftUI

/// Geri/ileri düğmelerinin üstündeki görünmez katman: kısa basış gider, basılı tutma ya da sağ tık
/// Safari'deki gibi önceki sayfaların listesini açar. SwiftUI'nin `Menu`'sü düğmenin görünümünü değiştirdiği
/// ve basılı tutmayı ayırt etmediği için AppKit kullanılır.
struct HistoryStepsMenu: NSViewRepresentable {
    let tab: BrowserTab
    let back: Bool
    let isEnabled: Bool

    func makeNSView(context: Context) -> CatcherView { CatcherView() }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.tab = tab
        view.back = back
        view.isEnabled = isEnabled
    }

    final class CatcherView: NSView {
        weak var tab: BrowserTab?
        var back = true
        var isEnabled = false
        private static let holdDelay: TimeInterval = 0.35

        override var mouseDownCanMoveWindow: Bool { false }
        // VoiceOver alttaki gerçek düğmeyi görür.
        override func isAccessibilityElement() -> Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            isEnabled ? super.hitTest(point) : nil
        }

        override func mouseDown(with event: NSEvent) {
            let deadline = Date().addingTimeInterval(Self.holdDelay)
            while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline,
                                               inMode: .eventTracking, dequeue: true) {
                guard next.type == .leftMouseUp else { continue }
                if bounds.contains(convert(next.locationInWindow, from: nil)) { step() }
                return
            }
            showMenu()
        }

        override func rightMouseDown(with event: NSEvent) { showMenu() }

        private func step() {
            if back { tab?.goBack() } else { tab?.goForward() }
        }

        private func showMenu() {
            guard let menu = makeMenu() else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
        }

        func makeMenu() -> NSMenu? {
            guard let tab else { return nil }
            let steps = tab.historySteps(back: back)
            guard !steps.isEmpty else { return nil }
            let menu = NSMenu()
            for step in steps {
                let title = step.title.count > 60 ? String(step.title.prefix(59)) + "…" : step.title
                let item = MenuAction(title: title) { [weak tab] in
                    // ⌘ basılıysa sayfa yeni sekmede açılır, bu sekme yerinde kalır.
                    if NSEvent.modifierFlags.contains(.command), let tab, !tab.isPrivate, !tab.isMini {
                        tab.store?.openTab(url: step.url, after: tab, select: false)
                    } else {
                        step.go()
                    }
                }
                item.toolTip = step.url.absoluteString
                item.image = Self.icon(for: step.url)
                menu.addItem(item)
            }
            return menu
        }

        private static func icon(for url: URL) -> NSImage? {
            let cached = FaviconCache.shared.cached(FaviconCache.rootIcon(for: url))?.copy() as? NSImage
            let image = cached ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
            image?.size = NSSize(width: 16, height: 16)
            return image
        }
    }
}
