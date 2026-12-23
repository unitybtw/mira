import AppKit
import UniformTypeIdentifiers
import WebKit

/// Açık bir ekran görüntüsü seçimi: sayfa o anki haliyle dondurulur, alan bu görüntünün üstünde seçilir.
@MainActor
final class CaptureSession: ObservableObject, Identifiable {
    let id = UUID()
    let tab: BrowserTab
    /// Sayfanın seçim başladığı andaki görüntüsü; ne görünüyorsa o kaydedilir.
    let image: CGImage
    /// Görüntünün ekrandaki boyutu (nokta).
    let size: CGSize

    /// Seçilen alan; nil ise görünen sayfanın tamamı.
    @Published var selection: CGRect?
    /// Ekranda görünmeyen kısımlarıyla birlikte bütün sayfa.
    @Published var isFullPage = false
    /// PDF gibi WebKit'in kendi gösterdiği belgelerde yalnızca görünen kısım alınabilir.
    @Published var offersFullPage = true
    @Published var isDragging = false
    @Published var isWorking = false
    /// Görüntü alındı: kısa bir parlamadan sonra katman kapanır.
    @Published var isDone = false

    init(tab: BrowserTab, image: CGImage, size: CGSize) {
        self.tab = tab
        self.image = image
        self.size = size
    }

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    /// Aydınlık kalan bölüm.
    var visibleRect: CGRect { isFullPage ? bounds : selection ?? bounds }

    func nudge(x: CGFloat, y: CGFloat) {
        guard let selection, !isFullPage else { return }
        self.selection = PageCapture.moved(selection, by: CGSize(width: x, height: y), in: bounds)
    }
}

enum PageCapture {
    struct Shot: @unchecked Sendable {
        let image: CGImage
        /// Resmin nokta cinsinden boyutu; Retina görüntüler yapıştırıldığında iki kat büyük çıkmaz.
        let size: CGSize
    }

    // MARK: - Seçim

    static func moved(_ rect: CGRect, by offset: CGSize, in bounds: CGRect) -> CGRect {
        var rect = rect
        rect.origin.x = min(max(rect.minX + offset.width, bounds.minX), bounds.maxX - rect.width)
        rect.origin.y = min(max(rect.minY + offset.height, bounds.minY), bounds.maxY - rect.height)
        return rect
    }

    static func rect(from start: CGPoint, to end: CGPoint, in bounds: CGRect) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            .intersection(bounds)
    }

    /// Seçilen alanın görüntüdeki karşılığı.
    static func crop(_ image: CGImage, size: CGSize, to selection: CGRect?) -> Shot? {
        guard let selection else { return Shot(image: image, size: size) }
        guard size.width > 0, size.height > 0 else { return nil }
        let x = CGFloat(image.width) / size.width, y = CGFloat(image.height) / size.height
        let pixels = CGRect(x: selection.minX * x, y: selection.minY * y, width: selection.width * x, height: selection.height * y)
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let cropped = image.cropping(to: pixels) else { return nil }
        return Shot(image: cropped, size: CGSize(width: pixels.width / x, height: pixels.height / y))
    }

    // MARK: - Tüm sayfa

    private static let maxPixels: CGFloat = 120_000_000

    /// Sayfanın tamamı. WebKit'in ekran görüntüsü ekranın dışında kalan bölümleri boş bırakır; PDF çıktısı ise sayfayı
    /// kaydırmadan eksiksiz çizer. Uzun sayfaları birkaç PDF sayfasına böldüğü için parçalar alt alta birleştirilir.
    @MainActor
    static func fullPage(of webView: WKWebView) async -> Shot? {
        guard let data = try? await webView.pdf(configuration: WKPDFConfiguration()) else { return nil }
        let scale = webView.window?.backingScaleFactor ?? 2
        return await Task.detached(priority: .userInitiated) { draw(pdf: data, scale: scale) }.value
    }

    static func draw(pdf data: Data, scale: CGFloat) -> Shot? {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else { return nil }
        let pages = (1...max(1, document.numberOfPages)).compactMap(document.page(at:))
        let boxes = pages.map { $0.getBoxRect(.mediaBox) }
        let width = boxes.map(\.width).max() ?? 0, height = boxes.map(\.height).reduce(0, +)
        guard width > 0, height > 0 else { return nil }
        // Çok uzun sayfalar belleği doldurmasın: önce keskinlikten vazgeçilir.
        let scale = min(scale, (maxPixels / (width * height)).squareRoot())
        guard let context = CGContext(data: nil, width: Int((width * scale).rounded()), height: Int((height * scale).rounded()),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        var top = height
        for (page, box) in zip(pages, boxes) {
            top -= box.height
            context.saveGState()
            context.translateBy(x: -box.minX, y: top - box.minY)
            context.clip(to: box)
            context.drawPDFPage(page)
            context.restoreGState()
        }
        return context.makeImage().map { Shot(image: $0, size: CGSize(width: width, height: height)) }
    }

    // MARK: - Kaydetme

    static func png(_ shot: Shot) -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: shot.image)
        bitmap.size = shot.size
        return bitmap.representation(using: .png, properties: [:])
    }

    @MainActor private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()

    /// "example.com 2026-12-24 at 14.03.22.png"
    @MainActor
    static func filename(host: String?, date: Date = Date()) -> String {
        DownloadManager.safeFilename("\(host ?? "Screenshot") \(timestamp.string(from: date)).png")
    }

    /// Var olan bir dosyanın üstüne yazmadan kaydeder.
    static func save(_ data: Data, named name: String, in folder: URL) throws -> URL {
        let base = (name as NSString).deletingPathExtension
        for counter in 0..<100 {
            let url = folder.appendingPathComponent(counter == 0 ? name : "\(base) (\(counter)).png")
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    @MainActor
    static func copy(_ png: Data, _ shot: Shot) {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        // Eski uygulamalar TIFF ister; bütün sayfanın sıkıştırılmamış hali ise yüzlerce MB tutabilir.
        if shot.image.width * shot.image.height < 20_000_000 {
            let bitmap = NSBitmapImageRep(cgImage: shot.image)
            bitmap.size = shot.size
            if let tiff = bitmap.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}

extension WKWebView {
    private typealias SetFlag = @convention(c) (NSObject, Selector, Bool) -> Void

    /// Seçim katmanı açıkken alttaki sayfa fareyi izlemesin: yoksa imleci kendi imleciyle değiştirir.
    func ignoreMouse(_ isIgnored: Bool) {
        let selector = NSSelectorFromString("_setIgnoresNonWheelEvents:")
        guard responds(to: selector) else { return }
        unsafeBitCast(method(for: selector), to: SetFlag.self)(self, selector, isIgnored)
    }
}

// MARK: - Seçimin akışı

extension BrowserStore {
    /// Arc'taki "Capture" gibi: sayfa dondurulur, kullanıcı alan seçer ya da bütün sayfayı alır. Açıkken yeniden basınca kapanır.
    func captureScreenshot(of tab: BrowserTab?) {
        if captureSession != nil { endCapture(); return }
        guard let tab, tab.displayURL != nil, tab.failure == nil else { return }
        let webView = tab.webView
        guard webView.bounds.width > 40, webView.bounds.height > 40 else { return }
        hidePalette()
        tab.reader = nil
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            MainActor.assumeIsolated {
                guard let self, self.captureSession == nil else { return }
                guard let image = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    self.captureNotice("Couldn't take a screenshot", icon: "exclamationmark.triangle", for: tab)
                    return
                }
                webView.window?.makeFirstResponder(webView)
                webView.ignoreMouse(true)
                let session = CaptureSession(tab: tab, image: image, size: webView.bounds.size)
                self.beginCapture(session)
                Task { @MainActor in
                    let type = try? await webView.callAsyncJavaScript("return document.contentType", contentWorld: .defaultClient) as? String
                    if type == "application/pdf" { session.offersFullPage = false }
                }
            }
        }
    }

    /// `saving` ise İndirilenler'e yazar, değilse panoya kopyalar.
    func finishCapture(saving: Bool) {
        guard let session = captureSession, !session.isWorking, !session.isDone, !session.isDragging else { return }
        session.isWorking = true
        let tab = session.tab, selection = session.selection, image = session.image, size = session.size
        Task { @MainActor in
            let shot = session.isFullPage
                ? await PageCapture.fullPage(of: tab.webView)
                : PageCapture.crop(image, size: size, to: selection)
            let data = await Task.detached(priority: .userInitiated) { shot.flatMap(PageCapture.png) }.value
            // Bu sırada vazgeçildiyse panoya dokunulmaz.
            guard self.captureSession === session else { return }
            guard let shot, let data else {
                session.isWorking = false
                self.captureNotice("Couldn't take a screenshot", icon: "exclamationmark.triangle", for: tab)
                return
            }
            var saved: URL?
            if saving {
                let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                saved = try? PageCapture.save(data, named: PageCapture.filename(host: SiteIdentity.display(tab.displayURL)), in: folder)
                guard saved != nil else {
                    session.isWorking = false
                    self.captureNotice("Couldn't save to Downloads", icon: "exclamationmark.triangle", for: tab)
                    return
                }
            } else {
                PageCapture.copy(data, shot)
            }
            NSSound(named: "Grab")?.play()
            session.isDone = true
            try? await Task.sleep(for: .milliseconds(220))
            if self.captureSession === session { self.endCapture() }
            if let saved {
                self.captureNotice("Saved to Downloads", icon: "arrow.down.circle", for: tab, action: .reveal(saved))
            } else {
                self.captureNotice("Screenshot copied", icon: "camera.viewfinder", for: tab)
            }
        }
    }

    private func captureNotice(_ message: String, icon: String, for tab: BrowserTab, action: Toast.Action? = nil) {
        if tab.isPrivate {
            DownloadManager.shared.notify(message, icon: icon, in: tab.webView, isPrivate: true)
        } else {
            showToast(message, icon: icon, action: action)
        }
    }

    /// Seçim açıkken klavye sayfaya değil seçime gider: Esc vazgeçer, Enter kopyalar, oklar alanı kaydırır.
    func handleCaptureKey(_ event: NSEvent) -> Bool {
        guard let session = captureSession, event.window === session.tab.webView.window,
              !(event.window?.firstResponder is NSText) else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags.contains(.command) || flags.contains(.control) {
            guard flags == .command else { return false }
            switch event.charactersIgnoringModifiers {
            case "c": finishCapture(saving: false)
            case "s": finishCapture(saving: true)
            default: return false
            }
            return true
        }
        let step: CGFloat = flags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: endCapture()
        case 36, 76: finishCapture(saving: false)
        case 123: session.nudge(x: -step, y: 0)
        case 124: session.nudge(x: step, y: 0)
        case 125: session.nudge(x: 0, y: step)
        case 126: session.nudge(x: 0, y: -step)
        default: break
        }
        return true
    }
}
