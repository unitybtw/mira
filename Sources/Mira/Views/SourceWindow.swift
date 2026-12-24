import AppKit

/// "View Page Source" pencereleri. Kaynak web sayfası olarak değil düz metin olarak gösterilir; içindeki hiçbir şey çalışmaz.
@MainActor
final class SourceWindows: NSObject, NSWindowDelegate {
    static let shared = SourceWindows()

    private var windows: [NSWindow] = []

    func open(_ source: PageSource, host: String) {
        let window = SourceWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("MiraSource")
        window.title = "Source of \(host)"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 420, height: 280)
        window.delegate = self
        let scrollView = Self.makeTextView()
        window.contentView = scrollView
        if let last = windows.last {
            window.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 26, y: last.frame.maxY - 26))
        } else {
            window.center()
        }
        windows.append(window)
        window.makeKeyAndOrderFront(nil)

        guard let textView = scrollView.documentView as? NSTextView else { return }
        window.makeFirstResponder(textView)
        Task { @MainActor in
            // Renklendirme uzun sayfalarda zaman alır; pencere beklemeden açılır.
            let text = await Task.detached(priority: .userInitiated) { SourceHighlighter.attributed(source.text, isMarkup: source.isMarkup) }.value
            textView.textStorage?.setAttributedString(text.value)
            (scrollView.verticalRulerView as? LineNumbers)?.textChanged()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        window.delegate = nil
        windows.removeAll { $0 === window }
    }

    private static func makeTextView() -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        // Satır numaraları için TextKit 1; yalnızca görünen bölüm yerleştirildiğinden uzun kaynaklar da hızlı açılır.
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.isEditable = false
        textView.isRichText = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.textContainerInset = NSSize(width: 4, height: 10)
        scrollView.verticalRulerView = LineNumbers(textView: textView, scrollView: scrollView)
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        return scrollView
    }
}

extension PageSource {
    var isMarkup: Bool { isHTML || type.hasSuffix("xml") }
}

/// ⌘F ve ⌘G bu pencerenin kendi arama çubuğuna gider; menüdeki komutlar arkadaki web sayfasında arardı.
private final class SourceWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: NSTextFinder.Action? = switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("f", .command): .showFindInterface
        case ("g", .command): .nextMatch
        case ("g", [.command, .shift]): .previousMatch
        default: nil
        }
        guard let action, let textView = (contentView as? NSScrollView)?.documentView as? NSTextView else {
            return super.performKeyEquivalent(with: event)
        }
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
        return true
    }
}

/// Soldaki satır numaraları. Kaydırılmış uzun satırın yalnızca ilk parçası numaralanır.
private final class LineNumbers: NSRulerView {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private static let attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: NSColor.tertiaryLabelColor,
    ]
    /// Her satırın başladığı yer.
    private var starts = [0]
    private weak var textView: NSTextView?

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        clipsToBounds = true
        ruleThickness = 40
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSView.frameDidChangeNotification, object: textView)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func redraw() { needsDisplay = true }

    func textChanged() {
        guard let text = textView?.string as NSString? else { return }
        starts = [0]
        var location = 0
        while location < text.length {
            let end = NSMaxRange(text.lineRange(for: NSRange(location: location, length: 0)))
            guard end > location else { break }
            location = end
            starts.append(location)
        }
        ruleThickness = max(40, CGFloat(String(starts.count).count) * 7 + 18)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        let offset = convert(NSPoint.zero, from: textView).y + textView.textContainerOrigin.y
        let visible = layout.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        let characters = layout.characterRange(forGlyphRange: visible, actualGlyphRange: nil)
        // İlk görünen satır ikili aramayla bulunur; on binlerce satır her kaydırmada gezilmez.
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= characters.location { low = middle } else { high = middle - 1 }
        }
        let length = (textView.string as NSString).length
        for line in low..<starts.count where starts[line] < length {
            guard starts[line] <= NSMaxRange(characters) else { break }
            let glyph = layout.glyphIndexForCharacter(at: starts[line])
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let label = "\(line + 1)" as NSString
            let size = label.size(withAttributes: Self.attributes)
            // Numara, satırın yazısıyla aynı çizgiye oturur.
            let baseline = offset + fragment.minY + layout.location(forGlyphAt: glyph).y
            label.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: baseline - Self.font.ascender), withAttributes: Self.attributes)
        }
    }
}

/// HTML ve XML kaynağını renklendirir: etiketler, öznitelikler, değerler ve yorumlar.
enum SourceHighlighter {
    struct Text: @unchecked Sendable { let value: NSAttributedString }

    /// Bundan uzun kaynak renksiz gösterilir; pencere yavaşlamasın.
    private static let maxLength = 3_000_000

    static func attributed(_ text: String, isMarkup: Bool) -> Text {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])
        guard isMarkup, result.length < maxLength else { return Text(value: result) }
        result.beginEditing()
        for (range, color) in tokens(in: Array(text.utf16)) { result.addAttribute(.foregroundColor, value: color, range: range) }
        result.endEditing()
        return Text(value: result)
    }

    private static let comment = color(light: (0.42, 0.45, 0.50), dark: (0.56, 0.59, 0.64))
    private static let tag = color(light: (0.76, 0.10, 0.33), dark: (1.00, 0.48, 0.62))
    private static let string = color(light: (0.06, 0.43, 0.24), dark: (0.50, 0.85, 0.60))
    private static let attribute = color(light: (0.44, 0.22, 0.72), dark: (0.77, 0.64, 1.00))

    private static func color(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let (red, green, blue) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
    }

    /// Bozuk HTML'de de takılmadan ilerleyen tek geçişlik okuyucu.
    static func tokens(in text: [UInt16]) -> [(NSRange, NSColor)] {
        var tokens: [(NSRange, NSColor)] = []
        let count = text.count
        var index = 0

        func add(_ start: Int, _ end: Int, _ color: NSColor) {
            if end > start { tokens.append((NSRange(location: start, length: end - start), color)) }
        }
        func matches(_ word: String, at start: Int) -> Bool {
            var position = start
            for unit in word.utf16 {
                guard position < count else { return false }
                let value = text[position]
                guard value == unit || (65...90).contains(value) && value + 32 == unit else { return false }
                position += 1
            }
            return true
        }
        func find(_ word: String, from start: Int) -> Int {
            let first = word.utf16.first!
            var position = start
            while position < count {
                if text[position] == first, matches(word, at: position) { return position }
                position += 1
            }
            return count
        }
        func isSpace(_ unit: UInt16) -> Bool { unit == 32 || (9...13).contains(unit) }
        func isLetter(_ unit: UInt16) -> Bool { (65...90).contains(unit) || (97...122).contains(unit) }

        let less = UInt16(60), greater = UInt16(62), slash = UInt16(47), equals = UInt16(61)
        while index < count {
            guard text[index] == less, index + 1 < count else { index += 1; continue }
            if matches("<!--", at: index) {
                let end = min(count, find("-->", from: index + 4) + 3)
                add(index, end, comment)
                index = end
                continue
            }
            if text[index + 1] == 33 || text[index + 1] == 63 {
                let end = min(count, find(">", from: index) + 1)
                add(index, end, comment)
                index = end
                continue
            }
            let isClosing = text[index + 1] == slash
            let nameStart = index + (isClosing ? 2 : 1)
            guard nameStart < count, isLetter(text[nameStart]) else { index += 1; continue }
            var position = nameStart
            while position < count, !isSpace(text[position]), text[position] != greater, text[position] != slash { position += 1 }
            add(index, position, tag)
            let raw = isClosing ? nil : ["script", "style"].first { $0.utf16.count == position - nameStart && matches($0, at: nameStart) }

            while position < count, text[position] != greater {
                let unit = text[position]
                if isSpace(unit) || unit == slash || unit == equals { position += 1; continue }
                if unit == 34 || unit == 39 {
                    let start = position
                    position += 1
                    while position < count, text[position] != unit { position += 1 }
                    position = min(count, position + 1)
                    add(start, position, string)
                    continue
                }
                let start = position
                let isValue = text[position - 1] == equals
                while position < count, !isSpace(text[position]), text[position] != greater,
                      isValue || (text[position] != equals && text[position] != slash) { position += 1 }
                add(start, position, isValue ? string : attribute)
            }
            if position < count { add(position, position + 1, tag); position += 1 }
            // Betik ve stil içindeki "<" etiket başlatmaz.
            if let raw { position = find("</" + raw, from: position) }
            index = position
        }
        return tokens
    }
}
