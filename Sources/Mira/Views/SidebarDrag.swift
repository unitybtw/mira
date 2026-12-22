import AppKit
import SwiftUI

/// Kenar çubuğunda Arc tarzı sekme sürükleme.
///
/// Eskiden macOS'un sistem sürüklemesi kullanılıyordu: tutulan sekme kenar çubuğundan kopup imleçte yüzen
/// yarı saydam bir resme dönüşüyor, bırakınca aniden kayboluyor, satır da yerine gecikmeyle dönüyordu.
/// Artık sekmenin kendisi kenar çubuğunda havaya kalkar ve imleci izler (liste satırları sütundan çıkmaz),
/// diğer sekmeler canlı olarak yer açar; bırakınca boşalan yerine yaylı bir animasyonla oturur.
/// Web alanına çekilirse bölünmüş görünüm önizlemesi çıkar, bırakınca yan yana açılır.
@MainActor
final class SidebarDrag: ObservableObject {
    static let shared = SidebarDrag()

    enum Zone: Hashable {
        /// Sabit sekmelerle bugünkü sekmeler arasındaki çizgi: üzerine gelen sekme sabitlenir.
        case pin
        /// "New Tab" satırı: üzerine gelen sekme bugünün sekmelerine iner.
        case unpin
        case folder(UUID)
        case group(UUID)
    }

    // Yüzen kopyanın durumu (yalnızca kopya ve klasör/grup satırları izler).
    @Published private(set) var tabID: UUID?
    @Published private(set) var ghost: CGRect = .zero
    @Published private(set) var isLifted = false
    @Published private(set) var isOutside = false
    /// Bölünmüş görünüme bırakıldı: kopya seçilen yarıya doğru süzülüp kaybolur.
    @Published private(set) var isDropping = false
    @Published private(set) var targetFolder: UUID?
    @Published private(set) var targetGroup: UUID?

    // Yerleşim bilgisi: her karede değişebilir, görünümleri yeniden çizdirmesin diye yayınlanmaz.
    fileprivate var rowBook = FrameBook<UUID>()
    fileprivate var zoneBook = FrameBook<Zone>()
    var rowFrames: [UUID: CGRect] { rowBook.frames }
    var zoneFrames: [Zone: CGRect] { zoneBook.frames }
    var sidebarFrame: CGRect = .zero
    var webFrame: CGRect = .zero

    /// İmlecin, tutulan satırın içindeki yeri (0…1). Satır karoya dönüşse de aynı noktadan tutulur.
    private var grab = CGPoint(x: 0.5, y: 0.5)
    private var lastTarget: UUID?
    private var lastZone: Zone?
    /// Sürükleme başladıktan sonra fare doğrudan pencereden izlenir: sekme bölüm değiştirince
    /// (sabit → bugün, liste → favori) SwiftUI satırı yeniden kurar ve kendi hareket algısı kopardı.
    private var monitor: Any?
    private var globalUpMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var calibration = CGSize.zero
    /// Sekme listesinin kaydırıcısı ve imlecin son yeri: imleç dururken de liste kaymaya devam eder.
    var scroller: SidebarScroller? { scrollers.last }
    /// Alan değişirken eski ve yeni liste kısa süre birlikte durur; kapanan yalnızca kendini çıkarır.
    private var scrollers: [SidebarScroller] = []

    fileprivate func setScroller(_ view: SidebarScroller, isPresent: Bool) {
        scrollers.removeAll { $0 === view }
        if isPresent { scrollers.append(view) }
    }

    private var lastLocation = CGPoint.zero

    static let liftSpring = Animation.spring(response: 0.26, dampingFraction: 0.78)
    static let settleSpring = Animation.spring(response: 0.34, dampingFraction: 0.86)

    var isActive: Bool { tabID != nil }

    // MARK: - Başlangıç

    func begin(_ tab: BrowserTab, at location: CGPoint, current: CGPoint, store: BrowserStore) {
        guard tabID == nil, let frame = rowFrames[tab.id], frame.width > 0, frame.height > 0,
              let event = NSApp.currentEvent, let mouse = Self.point(of: event) else { return }
        // Pencere koordinatı ile SwiftUI koordinatı arasındaki fark bir kez ölçülür.
        calibration = CGSize(width: current.x - mouse.x, height: current.y - mouse.y)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self, weak tab, weak store] event in
            guard let self, let tab, let store else { return event }
            switch event.type {
            case .leftMouseDragged:
                if let point = self.location(of: event) { self.update(tab, to: point, store: store) }
            case .leftMouseUp:
                self.end(tab, at: self.location(of: event) ?? .zero, store: store)
            case .keyDown where event.keyCode == 53:
                // Esc: bölünmüş görünüm bırakılmaz, sekme bulunduğu yere oturur.
                self.end(tab, at: .zero, store: store, cancelled: true)
                return nil
            default: break
            }
            return event
        }
        // Fare uygulama dışına çıkıp bırakılırsa veya başka uygulamaya geçilirse sürükleme asılı kalmasın.
        globalUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self, weak tab, weak store] _ in
            Task { @MainActor in
                guard let self, let tab, let store, self.tabID == tab.id else { return }
                self.end(tab, at: .zero, store: store, cancelled: true)
            }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self, weak tab, weak store] _ in
            MainActor.assumeIsolated {
                guard let self, let tab, let store, self.tabID == tab.id else { return }
                self.end(tab, at: .zero, store: store, cancelled: true)
            }
        }
        grab = CGPoint(x: (location.x - frame.minX) / frame.width, y: (location.y - frame.minY) / frame.height)
        lastTarget = nil
        lastZone = nil
        ghost = frame
        isOutside = false
        isDropping = false
        targetFolder = nil
        targetGroup = nil
        tabID = tab.id
        store.draggingTabID = tab.id
        withAnimation(Self.liftSpring) { isLifted = true }
    }

    /// Olayın pencere içindeki yeri, SwiftUI gibi sol üstten ölçülmüş.
    private static func point(of event: NSEvent) -> CGPoint? {
        guard let content = event.window?.contentView else { return nil }
        let point = event.locationInWindow
        return CGPoint(x: point.x, y: content.bounds.height - point.y)
    }

    private func location(of event: NSEvent) -> CGPoint? {
        Self.point(of: event).map { CGPoint(x: $0.x + calibration.width, y: $0.y + calibration.height) }
    }

    private func stopMonitoring() {
        scroller?.setVelocity(0)
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let globalUpMonitor { NSEvent.removeMonitor(globalUpMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        monitor = nil
        globalUpMonitor = nil
        resignObserver = nil
    }

    // MARK: - Sürüklerken

    func update(_ tab: BrowserTab, to location: CGPoint, store: BrowserStore) {
        guard tabID == tab.id else { return }
        lastLocation = location

        // Kenar çubuğunun dışı: bölünmüş görünüm.
        let outside = location.x > sidebarFrame.maxX + 6 || location.x < sidebarFrame.minX - 6
        if outside != isOutside {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { isOutside = outside }
        }
        if outside {
            scroller?.setVelocity(0)
            if targetFolder != nil || targetGroup != nil {
                withAnimation(.easeOut(duration: 0.12)) {
                    targetFolder = nil
                    targetGroup = nil
                }
            }
            // Kenar çubuğunun dışında kopya küçük bir kart olarak imlecin yanında taşınır.
            let card = CGRect(x: location.x - 22, y: location.y - 20, width: min(230, max(160, sidebarFrame.width - 16)), height: 40)
            if abs(card.width - ghost.width) > 1 || abs(card.height - ghost.height) > 1 {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { ghost = card }
            } else {
                ghost = card
            }
            var side: SplitSide?
            if webFrame.contains(location), store.canDropIntoSplit(tab) {
                side = location.x < webFrame.midX ? .leading : .trailing
            }
            if store.splitDropSide != side {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { store.splitDropSide = side }
            }
            return
        }
        if store.splitDropSide != nil {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { store.splitDropSide = nil }
        }

        moveGhost(tab, to: location)
        reorder(tab, at: location, store: store)
        updateAutoScroll(tab, at: location, store: store)
    }

    // MARK: - Uzun listede kendiliğinden kayma

    /// Listenin görünen kısmı, SwiftUI koordinatlarında. Kaydırıcı henüz yoksa nil.
    private var viewport: CGRect? {
        scroller?.viewport.map { $0.offsetBy(dx: calibration.width, dy: calibration.height) }
    }

    /// Kaydırınca liste öğeleri görünen alanın dışına (favorilerin altına) taşar; orada isabet sayılmaz.
    private func isListVisible(at point: CGPoint) -> Bool {
        guard let viewport else { return true }
        return point.y >= viewport.minY && point.y <= viewport.maxY
    }

    /// İmleç listenin üst ya da alt kenarına yaklaşınca liste kayar; kenara ne kadar yakınsa o kadar hızlı.
    private func updateAutoScroll(_ tab: BrowserTab, at location: CGPoint, store: BrowserStore) {
        guard let scroller, let viewport, viewport.height > 0 else { return }
        scroller.onScroll = { [weak self, weak tab, weak store] in
            guard let self, let tab, let store, self.tabID == tab.id, !self.isOutside else { return }
            // İmleç kıpırdamasa da altındaki satır değişti.
            self.reorder(tab, at: self.lastLocation, store: store)
        }
        scroller.setVelocity(Self.scrollVelocity(at: location.y, in: viewport))
    }

    /// Saniyedeki kayma (nokta); yukarı eksi, aşağı artı.
    static func scrollVelocity(at y: CGFloat, in viewport: CGRect) -> CGFloat {
        let edge = min(44, viewport.height / 4)
        func speed(_ depth: CGFloat) -> CGFloat {
            let ratio = min(1, max(0, depth / edge))
            return ratio == 0 ? 0 : 50 + 650 * ratio * ratio
        }
        // Listenin epey üstü favorilerdir: oraya götürülen sekme listeyi kaydırmaz.
        if y < viewport.minY + edge { return y < viewport.minY - 20 ? 0 : -speed(viewport.minY + edge - y) }
        if y > viewport.maxY - edge { return speed(y - (viewport.maxY - edge)) }
        return 0
    }

    /// Kopya imleci izler. Liste satırı kendi sütununda kalır (yalnızca yukarı-aşağı), favori karosu serbest gezer.
    private func moveGhost(_ tab: BrowserTab, to location: CGPoint) {
        let slot = rowFrames[tab.id] ?? ghost
        let size = slot.size
        var origin = CGPoint(x: slot.minX, y: location.y - grab.y * size.height)
        if tab.isFavorite { origin.x = location.x - grab.x * size.width }
        origin.x = min(max(origin.x, sidebarFrame.minX + 4), sidebarFrame.maxX - size.width - 4)
        origin.y = min(max(origin.y, sidebarFrame.minY + 4), sidebarFrame.maxY - size.height - 4)
        let next = CGRect(origin: origin, size: size)
        // Satır karoya (ya da karo satıra) dönüşünce boyut yumuşakça değişir.
        if abs(size.width - ghost.width) > 1 || abs(size.height - ghost.height) > 1 {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { ghost = next }
        } else {
            ghost = next
        }
    }

    private func reorder(_ tab: BrowserTab, at location: CGPoint, store: BrowserStore) {
        let point = CGPoint(x: min(max(location.x, sidebarFrame.minX + 14), sidebarFrame.maxX - 14), y: location.y)

        let listVisible = isListVisible(at: point)
        let target = rowFrames.lazy.filter { $0.key != tab.id && $0.value.contains(point) }
            .compactMap { row in store.tabs.first { $0.id == row.key } }
            .first { listVisible || $0.isFavorite }

        // Klasör: üzerindeyken vurgulanır, bırakınca içine girer.
        let folder = zoneFrames.first { key, frame in
            guard listVisible else { return false }
            if case .folder = key { return frame.contains(point) } else { return false }
        }
        var folderID: UUID?
        if case .folder(let id)? = folder?.key { folderID = id }
        // Kapalı klasörde yalnızca seçili sekme görünür: onun üstü de klasörün kendisi sayılır,
        // yoksa sürüklenen sekme kapalı klasöre girip imlecin altında gözden kaybolur.
        if folderID == nil, let id = target?.folderID, store.folders.first(where: { $0.id == id })?.isExpanded == false {
            folderID = id
        }
        if let id = folderID {
            // Sekmenin zaten bulunduğu klasör hedef sayılmaz (önceki vurgu da kalkar).
            let highlighted = tab.folderID == id ? nil : id
            if targetFolder != highlighted || targetGroup != nil {
                withAnimation(.easeOut(duration: 0.12)) {
                    targetFolder = highlighted
                    targetGroup = nil
                }
            }
            lastTarget = nil
            return
        }
        if targetFolder != nil { withAnimation(.easeOut(duration: 0.12)) { targetFolder = nil } }

        // Bugünün sekme grubu: üzerindeyken vurgulanır, bırakınca içine girer.
        let group = zoneFrames.first { key, frame in
            guard listVisible else { return false }
            if case .group = key { return frame.contains(point) } else { return false }
        }
        var groupID: UUID?
        if case .group(let id)? = group?.key { groupID = id }
        if groupID == nil, let id = target?.groupID, store.groups.first(where: { $0.id == id })?.isExpanded == false {
            groupID = id
        }
        if let id = groupID {
            let highlighted = tab.groupID == id ? nil : id
            if targetGroup != highlighted {
                withAnimation(.easeOut(duration: 0.12)) { targetGroup = highlighted }
            }
            lastTarget = nil
            return
        }
        if targetGroup != nil { withAnimation(.easeOut(duration: 0.12)) { targetGroup = nil } }

        // Ayırıcı çizgi ve "New Tab": bölüm değiştirir (boş bölüme bırakmak için de gerekli).
        if listVisible, let zone = [Zone.pin, .unpin].first(where: { zoneFrames[$0]?.contains(point) == true }) {
            if lastZone != zone {
                lastZone = zone
                lastTarget = nil
                store.setPinned(tab, zone == .pin)
            }
            return
        }
        lastZone = nil

        // Başka bir sekmenin üstüne gelince canlı yer değiştirir.
        guard let target else {
            lastTarget = nil
            return
        }
        let hit = target.id
        guard hit != lastTarget else { return }
        lastTarget = hit
        store.move(tab, onto: target)
    }

    // MARK: - Bırakınca

    func end(_ tab: BrowserTab, at location: CGPoint, store: BrowserStore, cancelled isCancelled: Bool = false) {
        var cancelled = isCancelled
        guard tabID == tab.id, monitor != nil else { return }
        stopMonitoring()

        if isOutside {
            if !cancelled, let side = store.splitDropSide, webFrame.contains(location) {
                // Kopya seçilen yarının ortasına süzülüp erirken sayfa o yarıya açılır.
                let half = side == .leading
                    ? CGRect(x: webFrame.minX, y: webFrame.minY, width: webFrame.width / 2, height: webFrame.height)
                    : CGRect(x: webFrame.midX, y: webFrame.minY, width: webFrame.width / 2, height: webFrame.height)
                store.clearMarks()
                store.dropTabIntoSplit(tab, side: side)
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    ghost = CGRect(x: half.midX - ghost.width / 2, y: half.midY - ghost.height / 2,
                                   width: ghost.width, height: ghost.height)
                    isDropping = true
                    isLifted = false
                } completion: { [weak self] in
                    self?.finish(tab, store: store)
                }
                return
            }
            // Bırakılacak yer yoksa kopya kenar çubuğundaki yerine geri uçar.
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { isOutside = false }
            cancelled = true
        } else if !cancelled, let folder = targetFolder {
            store.moveTab(tab, toFolder: folder)
        } else if !cancelled, let group = targetGroup {
            store.moveTab(tab, toGroup: group)
        }
        // Birlikte seçilen öteki sekmeler de bırakılan yere gelir.
        if !cancelled, !isOutside { store.gatherMarks(around: tab) }
        if store.splitDropSide != nil {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { store.splitDropSide = nil }
        }

        // Yerleşim yeni yeri hesaplasın diye bir tur beklenir; sonra kopya boşluğa kayıp oturur.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.tabID == tab.id else { return }
            let slot = self.rowFrames[tab.id] ?? self.ghost
            withAnimation(Self.settleSpring) {
                self.ghost = slot
                self.isLifted = false
                self.targetFolder = nil
                self.targetGroup = nil
            } completion: { [weak self] in
                self?.finish(tab, store: store)
            }
        }
    }

    private func finish(_ tab: BrowserTab, store: BrowserStore) {
        guard tabID == tab.id else { return }
        // Kopya tam satırın üstündeyken ikisi aynı karede yer değiştirir: göz bir geçiş görmez.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            tabID = nil
            isLifted = false
            isOutside = false
            isDropping = false
            targetFolder = nil
            targetGroup = nil
            store.draggingTabID = nil
        }
        if store.splitDropSide != nil { store.splitDropSide = nil }
        lastTarget = nil
        lastZone = nil
        store.ensureDataStore(for: tab)
        store.scheduleSave()
    }
}

// MARK: - Kaydırma

/// Kenar çubuğundaki listenin arkasına konur; sürüklerken altındaki NSScrollView'u kaydırır.
struct SidebarAutoScroll: NSViewRepresentable {
    func makeNSView(context: Context) -> SidebarScroller { SidebarScroller() }
    func updateNSView(_ view: SidebarScroller, context: Context) {}
    static func dismantleNSView(_ view: SidebarScroller, coordinator: ()) { view.setVelocity(0) }
}

/// Kaydırma SwiftUI durumundan geçmez: her karede yalnızca liste kayar, kenar çubuğu yeniden çizilmez.
final class SidebarScroller: NSView {
    var onScroll: (() -> Void)?
    private var link: CADisplayLink?
    private var target: CGFloat = 0
    private var velocity: CGFloat = 0
    private var lastTime: CFTimeInterval = 0
    /// Kesirli konum: AppKit piksele yuvarlarken yavaş kaymadaki küçük adımlar kaybolmasın.
    private var position: CGFloat = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        SidebarDrag.shared.setScroller(self, isPresent: window != nil)
        if window == nil { setVelocity(0) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Listenin görünen kısmı; pencerenin sol üstünden ölçülür.
    var viewport: CGRect? {
        guard let clip = enclosingScrollView?.contentView, let content = window?.contentView else { return nil }
        let frame = clip.convert(clip.bounds, to: nil)
        return CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }

    /// 0 verilince hemen durur; yoksa istenen hıza yumuşakça çıkar.
    func setVelocity(_ value: CGFloat) {
        target = value
        if value == 0 {
            link?.invalidate()
            link = nil
            velocity = 0
        } else if link == nil {
            lastTime = 0
            let link = displayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let scroll = enclosingScrollView, let document = scroll.documentView else { return setVelocity(0) }
        defer { lastTime = link.timestamp }
        guard lastTime > 0 else { return }
        let elapsed = min(0.05, link.timestamp - lastTime)
        velocity += (target - velocity) * min(1, elapsed * 7)

        let clip = scroll.contentView
        // Kullanıcı bu arada tekerlekle kaydırdıysa oradan devam edilir.
        if abs(position - clip.bounds.origin.y) > 2 { position = clip.bounds.origin.y }
        position += velocity * elapsed * (document.isFlipped ? 1 : -1)
        var bounds = clip.bounds
        bounds.origin.y = position
        let next = clip.constrainBoundsRect(bounds).origin
        if abs(next.y - position) > 1 { position = next.y }
        // Listenin sonuna gelindi ya da adım henüz bir piksel etmedi.
        guard abs(next.y - clip.bounds.origin.y) > 0.01 else { return }
        clip.scroll(to: next)
        scroll.reflectScrolledClipView(clip)
        onScroll?()
    }
}

// MARK: - Satırlar

extension View {
    /// Kenar çubuğundaki sekme satırı ya da favori karosu sürüklenebilir olur.
    func sidebarDraggable(_ tab: BrowserTab, cornerRadius: CGFloat = Theme.rowRadius) -> some View {
        modifier(SidebarDraggable(tab: tab, cornerRadius: cornerRadius))
    }

    /// Sürüklenen sekmenin üzerine gelince yer değiştireceği satır (ör. bölünmüş görünüm satırı).
    func sidebarDropTarget(_ id: UUID) -> some View {
        modifier(FrameReporter(key: id, book: \.rowBook))
    }

    /// Ayırıcı, "New Tab" ya da klasör: üzerine bırakılınca sekmenin bölümünü değiştirir.
    func sidebarZone(_ zone: SidebarDrag.Zone) -> some View {
        modifier(FrameReporter(key: zone, book: \.zoneBook))
    }
}

/// Satırların yerleri, bildiren görünüme göre tutulur.
///
/// Alan değişirken eski ve yeni liste kısa süre birlikte durur ve aynı sekmeyi bildirebilir. Eskisi kapanınca
/// yalnızca kendi kaydı silinir; yoksa yeni listenin yerleri de gider ve sekmeler sürüklenemez olurdu.
private struct FrameBook<Key: Hashable> {
    private var entries: [Key: [(owner: ObjectIdentifier, frame: CGRect)]] = [:]
    /// Her anahtar için en son beliren görünümün yeri.
    private(set) var frames: [Key: CGRect] = [:]

    mutating func set(_ frame: CGRect, for key: Key, owner: ObjectIdentifier) {
        if let index = entries[key]?.firstIndex(where: { $0.owner == owner }) {
            entries[key]?[index].frame = frame
        } else {
            entries[key, default: []].append((owner, frame))
        }
        frames[key] = entries[key]?.last?.frame
    }

    mutating func remove(_ key: Key, owner: ObjectIdentifier) {
        entries[key]?.removeAll { $0.owner == owner }
        if entries[key]?.isEmpty == true { entries[key] = nil }
        frames[key] = entries[key]?.last?.frame
    }
}

private struct FrameReporter<Key: Hashable>: ViewModifier {
    final class Owner {
        var frame: CGRect?
        var isGone = false
    }

    let key: Key
    let book: ReferenceWritableKeyPath<SidebarDrag, FrameBook<Key>>
    @ViewState private var owner = Owner()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                owner.frame = frame
                // Kapanan görünümün geç kalan bildirimi kalıcı bir kayıt bırakmasın.
                guard !owner.isGone else { return }
                SidebarDrag.shared[keyPath: book].set(frame, for: key, owner: ObjectIdentifier(owner))
            }
            .onAppear {
                guard owner.isGone else { return }
                owner.isGone = false
                if let frame = owner.frame { SidebarDrag.shared[keyPath: book].set(frame, for: key, owner: ObjectIdentifier(owner)) }
            }
            .onDisappear {
                owner.isGone = true
                SidebarDrag.shared[keyPath: book].remove(key, owner: ObjectIdentifier(owner))
            }
    }
}

private struct SidebarDraggable: ViewModifier {
    let tab: BrowserTab
    let cornerRadius: CGFloat
    @EnvironmentObject private var store: BrowserStore

    func body(content: Content) -> some View {
        let isDragged = store.draggingTabID == tab.id
        content
            // Sürüklenirken satırın yerinde boş bir yuva kalır; kopya bırakılınca tam buraya oturur.
            .opacity(isDragged ? 0 : (store.draggingTabID != nil && store.markedIDs.contains(tab.id) ? 0.4 : 1))
            .background {
                if isDragged {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(store.theme.foreground.opacity(0.06))
                }
            }
            .modifier(FrameReporter(key: tab.id, book: \.rowBook))
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    // Yalnızca başlatır; sonrasını SidebarDrag pencereden izler.
                    .onChanged { value in
                        let drag = SidebarDrag.shared
                        guard !drag.isActive else { return }
                        drag.begin(tab, at: value.startLocation, current: value.location, store: store)
                        drag.update(tab, to: value.location, store: store)
                    }
            )
    }
}

// MARK: - Yüzen kopya

/// Kenar çubuğunun üstünde çizilen, tutulan sekmenin kendisi gibi görünen kopya.
struct SidebarDragGhost: View {
    @ObservedObject private var drag = SidebarDrag.shared
    @EnvironmentObject private var store: BrowserStore
    /// Bu katmanın pencere içindeki yeri; kopyanın koordinatları pencereye göre tutulur.
    @ViewState private var container: CGPoint = .zero

    var body: some View {
        Color.clear
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { container = $0 }
            .overlay(alignment: .topLeading) {
                if let id = drag.tabID, let tab = store.tabs.first(where: { $0.id == id }) {
                    let lifted = drag.isLifted || drag.isOutside
                    GhostContent(tab: tab, theme: store.theme, isTile: tab.isFavorite && !drag.isOutside,
                                 isCard: drag.isOutside)
                        .frame(width: drag.ghost.width, height: drag.ghost.height)
                        .overlay(alignment: .topTrailing) {
                            if store.markedIDs.count > 1, !drag.isOutside {
                                Text("\(store.markedIDs.count)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .frame(minWidth: 20, minHeight: 20)
                                    .background(Color.accentColor, in: Capsule())
                                    .offset(x: 6, y: -8)
                            }
                        }
                        .scaleEffect(drag.isDropping ? 0.85 : (drag.isLifted ? 1.04 : 1))
                        .shadow(color: .black.opacity(lifted ? (store.theme.isLight ? 0.2 : 0.42) : 0),
                                radius: drag.isOutside ? 20 : (lifted ? 14 : 0), y: lifted ? 7 : 0)
                        .opacity(drag.isDropping ? 0 : 1)
                        .offset(x: drag.ghost.minX - container.x, y: drag.ghost.minY - container.y)
                }
            }
            .allowsHitTesting(false)
    }
}

private struct GhostContent: View {
    @ObservedObject var tab: BrowserTab
    let theme: SpaceTheme
    let isTile: Bool
    /// Sayfanın üstünde taşınan küçük kart.
    var isCard = false

    var body: some View {
        let radius: CGFloat = isTile || isCard ? 12 : Theme.rowRadius
        ZStack {
            if isTile {
                FaviconView(tab: tab, size: 20)
            } else {
                HStack(spacing: 10) {
                    FaviconView(tab: tab)
                    Text(tab.title.isEmpty ? "New Tab" : tab.title)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .foregroundStyle(theme.foreground)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .padding(.trailing, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.selectedFill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        // Cam ya da saydam kenar çubuğunda kopya içini göstermesin diye altına alanın rengi konur.
        .background(theme.colors.first ?? .gray, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme.foreground.opacity(0.08), lineWidth: 0.5)
        )
        .environment(\.colorScheme, theme.isLight ? .light : .dark)
    }
}
