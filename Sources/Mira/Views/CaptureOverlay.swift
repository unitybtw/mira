import SwiftUI

/// Ekran görüntüsü katmanı: donmuş sayfanın üstünde alan seçilir; düğmeler seçimin yanına gelir.
struct CaptureOverlay: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject private var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var barSize = CGSize(width: 380, height: 44)

    init(session: CaptureSession) {
        self.session = session
        tab = session.tab
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: session.image, scale: 1)
                .resizable()
                .frame(width: session.size.width, height: session.size.height)

            // Seçilmeyen yerler kararır.
            CaptureHole(rect: session.visibleRect)
                .fill(.black.opacity(0.42), style: FillStyle(eoFill: true))

            if session.isFullPage || session.selection != nil {
                CaptureFrame(rect: session.visibleRect, showsHandles: !session.isFullPage && !session.isDone)
                    .transition(.opacity)
            }

            Rectangle()
                .fill(.white)
                .frame(width: session.visibleRect.width, height: session.visibleRect.height)
                .offset(x: session.visibleRect.minX, y: session.visibleRect.minY)
                .opacity(session.isDone ? 0.75 : 0)
                .animation(.easeOut(duration: 0.12), value: session.isDone)
                .allowsHitTesting(false)

            CaptureCanvas(session: session) { store.finishCapture(saving: false) }

            if session.isDragging, let selection = session.selection {
                CaptureSizeLabel(size: selection.size)
                    .position(labelCenter(for: selection))
                    .allowsHitTesting(false)
            }

            CaptureBar(session: session, isCompact: session.size.width < 520)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { barSize = $0 }
                .position(barCenter)
                .opacity(session.isDragging || session.isDone ? 0 : 1)
                .scaleEffect(session.isDragging || session.isDone ? 0.96 : 1)
                .allowsHitTesting(!session.isDragging && !session.isDone)
                .animation(BrowserStore.spring, value: barCenter)
                .animation(BrowserStore.snappy, value: session.isDragging)
        }
        .frame(width: session.size.width, height: session.size.height, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            // Pencere ya da panel boyutu değişti: donmuş görüntü artık sayfanın üstüne oturmaz.
            if abs(size.width - session.size.width) > 1 || abs(size.height - session.size.height) > 1 { close() }
        }
        .onChange(of: tab.displayURL) { close() }
        .onDisappear { close() }
    }

    private func close() {
        if store.captureSession === session { store.endCapture() }
    }

    /// Seçim yokken alt ortada; seçim varken altında, sığmıyorsa üstünde, o da olmazsa içinde.
    private var barCenter: CGPoint {
        let size = session.size, gap: CGFloat = 12
        guard let rect = session.selection, !session.isFullPage else {
            return CGPoint(x: size.width / 2, y: size.height - 22 - barSize.height / 2)
        }
        let half = barSize.width / 2 + 10
        let x = size.width > half * 2 ? min(max(rect.midX, half), size.width - half) : size.width / 2
        let needed = barSize.height + gap + 8
        let y: CGFloat
        if size.height - rect.maxY >= needed {
            y = rect.maxY + gap + barSize.height / 2
        } else if rect.minY >= needed {
            y = rect.minY - gap - barSize.height / 2
        } else {
            y = rect.maxY - gap - barSize.height / 2
        }
        return CGPoint(x: x, y: y)
    }

    private func labelCenter(for rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(rect.midX, 50), session.size.width - 50),
                y: rect.maxY + 34 < session.size.height ? rect.maxY + 20 : rect.maxY - 20)
    }
}

/// Karartmanın ortasındaki açıklık; bir seçimden ötekine akarak geçer.
private struct CaptureHole: Shape {
    var rect: CGRect

    var animatableData: CGRect.AnimatableData {
        get { rect.animatableData }
        set { rect.animatableData = newValue }
    }

    func path(in bounds: CGRect) -> Path {
        var path = Path(bounds)
        path.addRect(rect)
        return path
    }
}

private struct CaptureFrame: View {
    let rect: CGRect
    let showsHandles: Bool

    var body: some View {
        Rectangle()
            .strokeBorder(.white, lineWidth: 1.5)
            .shadow(color: .black.opacity(0.35), radius: 2)
            .overlay {
                if showsHandles, rect.width > 24, rect.height > 24 {
                    ForEach(CaptureHandle.corners, id: \.self) { corner in
                        Circle()
                            .fill(.white)
                            .frame(width: 9, height: 9)
                            .shadow(color: .black.opacity(0.4), radius: 1.5)
                            .position(x: rect.width * corner.x, y: rect.height * corner.y)
                    }
                }
            }
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

private struct CaptureSizeLabel: View {
    let size: CGSize

    var body: some View {
        Text(verbatim: "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))")
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(.black.opacity(0.7), in: Capsule())
    }
}

/// Seçim katmanının düğmeleri.
private struct CaptureBar: View {
    @ObservedObject var session: CaptureSession
    let isCompact: Bool
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        HStack(spacing: 4) {
            if !isCompact {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize()
                    .padding(.leading, 10)
                    .padding(.trailing, 6)
            }
            if session.offersFullPage {
                CaptureButton(title: "Full Page", systemImage: "arrow.up.and.down.text.horizontal", isCompact: isCompact, isOn: session.isFullPage) {
                    withAnimation(BrowserStore.spring) {
                        session.isFullPage.toggle()
                        if session.isFullPage { session.selection = nil }
                    }
                }
            }
            CaptureButton(title: "Save", systemImage: "arrow.down.to.line", hint: "Save to Downloads (⌘S)", isCompact: isCompact) {
                store.finishCapture(saving: true)
            }
            CaptureButton(title: "Copy", systemImage: "doc.on.doc", hint: "Copy to clipboard (↩)", isCompact: isCompact, isProminent: true) {
                store.finishCapture(saving: false)
            }
            CaptureButton(title: "Cancel", systemImage: "xmark", hint: "Cancel (Esc)", isCompact: true) { store.endCapture() }
        }
        .disabled(session.isWorking)
        .opacity(session.isWorking ? 0.45 : 1)
        .overlay { if session.isWorking { ProgressView().controlSize(.small) } }
        .padding(6)
        // Açık renkli sayfaların üstünde de okunsun.
        .background(.black.opacity(0.55), in: Capsule())
        .glassCapsule(tint: .black.opacity(Theme.usesGlass ? 0.5 : 0))
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.15), value: session.isWorking)
    }

    private var label: String {
        if session.isFullPage { return "Whole page, top to bottom" }
        guard let size = session.selection?.size else { return "Drag to select an area" }
        return "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }
}

private struct CaptureButton: View {
    let title: String
    let systemImage: String
    var hint: String?
    let isCompact: Bool
    var isOn = false
    var isProminent = false
    let action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
                if !isCompact { Text(title).font(.system(size: 12.5, weight: .semibold)) }
            }
            .fixedSize()
            .padding(.horizontal, isCompact ? 0 : 11)
            .frame(minWidth: 32, minHeight: 32)
            .foregroundStyle(isProminent || isOn ? .black : .white)
            .background(Capsule().fill(.white.opacity(isProminent || isOn ? (isHovered ? 0.85 : 1) : (isHovered ? 0.18 : 0))))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(hint ?? title)
    }
}

// MARK: - Fare

/// Seçimin tutulan yeri: köşe ya da kenar. 0 baş, 0.5 orta (o eksen değişmez), 1 son.
struct CaptureHandle: Hashable {
    let x: CGFloat, y: CGFloat

    static let corners = [CaptureHandle(x: 0, y: 0), CaptureHandle(x: 1, y: 0), CaptureHandle(x: 0, y: 1), CaptureHandle(x: 1, y: 1)]

    /// Noktanın altındaki kenar ya da köşe; yoksa nil.
    static func at(_ point: CGPoint, in rect: CGRect, reach: CGFloat = 8) -> CaptureHandle? {
        guard rect.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        // Küçük seçimlerde kenarlar bütün alanı kaplayıp taşımayı engellemesin.
        let inX = min(reach, rect.width / 4), inY = min(reach, rect.height / 4)
        let x: CGFloat = point.x < rect.minX + inX ? 0 : point.x > rect.maxX - inX ? 1 : 0.5
        let y: CGFloat = point.y < rect.minY + inY ? 0 : point.y > rect.maxY - inY ? 1 : 0.5
        return x == 0.5 && y == 0.5 ? nil : CaptureHandle(x: x, y: y)
    }

    func resize(_ rect: CGRect, to point: CGPoint, in bounds: CGRect) -> CGRect {
        // Karşı kenar yerinde kalır; tutulan kenar onu geçerse seçim öbür tarafa döner.
        let left = x == 0 ? point.x : rect.minX, right = x == 1 ? point.x : rect.maxX
        let top = y == 0 ? point.y : rect.minY, bottom = y == 1 ? point.y : rect.maxY
        return PageCapture.rect(from: CGPoint(x: left, y: top), to: CGPoint(x: right, y: bottom), in: bounds)
    }

    var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition = switch (x, y) {
        case (0, 0): .topLeft
        case (1, 0): .topRight
        case (0, 1): .bottomLeft
        case (1, 1): .bottomRight
        case (0, _): .left
        case (1, _): .right
        case (_, 0): .top
        default: .bottom
        }
        return .frameResize(position: position, directions: .all)
    }
}

/// Fareyi web görünümünden önce yakalayan katman.
private struct CaptureCanvas: NSViewRepresentable {
    let session: CaptureSession
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> CanvasView {
        let view = CanvasView()
        view.session = session
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ view: CanvasView, context: Context) {
        view.session = session
        view.onDoubleClick = onDoubleClick
    }

    final class CanvasView: NSView {
        private enum Drag {
            case new(CGPoint)
            case move(CGPoint, CGRect)
            case resize(CaptureHandle, CGRect)
        }

        weak var session: CaptureSession?
        var onDoubleClick: (() -> Void)?
        private var drag: Drag?

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        override func cursorUpdate(with event: NSEvent) { updateCursor(event) }
        override func mouseMoved(with event: NSEvent) { updateCursor(event) }

        private func updateCursor(_ event: NSEvent) {
            // Düğmelerin üstündeyken ok imleci kalır.
            guard window?.contentView?.superview?.hitTest(event.locationInWindow) === self else { NSCursor.arrow.set(); return }
            let point = convert(event.locationInWindow, from: nil)
            guard let session, !session.isFullPage, let rect = session.selection else { NSCursor.crosshair.set(); return }
            if let handle = CaptureHandle.at(point, in: rect) { handle.cursor.set() }
            else if rect.contains(point) { NSCursor.openHand.set() }
            else { NSCursor.crosshair.set() }
        }

        override func mouseDown(with event: NSEvent) {
            guard let session, !session.isWorking, !session.isDone else { return }
            let point = convert(event.locationInWindow, from: nil)
            let rect = session.isFullPage ? nil : session.selection
            if event.clickCount == 2, let rect, rect.contains(point) { drag = nil; onDoubleClick?(); return }
            if let rect, let handle = CaptureHandle.at(point, in: rect) { drag = .resize(handle, rect) }
            else if let rect, rect.contains(point) { drag = .move(point, rect); NSCursor.closedHand.set() }
            else { drag = .new(point) }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let session, let drag, !session.isWorking else { return }
            let point = convert(event.locationInWindow, from: nil)
            if !session.isDragging {
                session.isDragging = true
                session.isFullPage = false
            }
            session.selection = switch drag {
            case .new(let start): PageCapture.rect(from: start, to: point, in: session.bounds)
            case .move(let start, let rect):
                PageCapture.moved(rect, by: CGSize(width: point.x - start.x, height: point.y - start.y), in: session.bounds)
            case .resize(let handle, let rect): handle.resize(rect, to: point, in: session.bounds)
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard let session else { return }
            let moved = session.isDragging
            // Seçimin dışına yapılan tek tıklama ya da istemeden yapılan minik sürükleme seçimi bırakır.
            var isEmpty = false
            if case .new = drag { isEmpty = true }
            if let rect = session.selection, moved, rect.width >= 6, rect.height >= 6 { isEmpty = false } else if moved { isEmpty = true }
            drag = nil
            session.isDragging = false
            if isEmpty, session.selection != nil { withAnimation(BrowserStore.snappy) { session.selection = nil } }
            updateCursor(event)
        }

        // Sayfa donmuşken altta kaymasın.
        override func scrollWheel(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }
}
