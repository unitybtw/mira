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
    var rowFrames: [UUID: CGRect] = [:]
    var zoneFrames: [Zone: CGRect] = [:]
    var sidebarFrame: CGRect = .zero
    var webFrame: CGRect = .zero

    /// İmlecin, tutulan satırın içindeki yeri (0…1). Satır karoya dönüşse de aynı noktadan tutulur.
    private var grab = CGPoint(x: 0.5, y: 0.5)
    private var lastTarget: UUID?
    private var lastZone: Zone?
    /// Sürükleme başladıktan sonra fare doğrudan pencereden izlenir: sekme bölüm değiştirince
    /// (sabit → bugün, liste → favori) SwiftUI satırı yeniden kurar ve kendi hareket algısı kopardı.
    private var monitor: Any?
    private var calibration = CGSize.zero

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
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    // MARK: - Sürüklerken

    func update(_ tab: BrowserTab, to location: CGPoint, store: BrowserStore) {
        guard tabID == tab.id else { return }

        // Kenar çubuğunun dışı: bölünmüş görünüm.
        let outside = location.x > sidebarFrame.maxX + 6 || location.x < sidebarFrame.minX - 6
        if outside != isOutside {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { isOutside = outside }
        }
        if outside {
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

        // Klasör: üzerindeyken vurgulanır, bırakınca içine girer.
        let folder = zoneFrames.first { key, frame in
            if case .folder = key { return frame.contains(point) } else { return false }
        }
        if case .folder(let id)? = folder?.key {
            if targetFolder != id, tab.folderID != id {
                withAnimation(.easeOut(duration: 0.12)) {
                    targetFolder = id
                    targetGroup = nil
                }
            }
            lastTarget = nil
            return
        }
        if targetFolder != nil { withAnimation(.easeOut(duration: 0.12)) { targetFolder = nil } }

        // Bugünün sekme grubu: üzerindeyken vurgulanır, bırakınca içine girer.
        let group = zoneFrames.first { key, frame in
            if case .group = key { return frame.contains(point) } else { return false }
        }
        if case .group(let id)? = group?.key {
            if targetGroup != id, tab.groupID != id {
                withAnimation(.easeOut(duration: 0.12)) { targetGroup = id }
            }
            lastTarget = nil
            return
        }
        if targetGroup != nil { withAnimation(.easeOut(duration: 0.12)) { targetGroup = nil } }

        // Ayırıcı çizgi ve "New Tab": bölüm değiştirir (boş bölüme bırakmak için de gerekli).
        if let zone = [Zone.pin, .unpin].first(where: { zoneFrames[$0]?.contains(point) == true }) {
            if lastZone != zone {
                lastZone = zone
                lastTarget = nil
                store.setPinned(tab, zone == .pin)
            }
            return
        }
        lastZone = nil

        // Başka bir sekmenin üstüne gelince canlı yer değiştirir.
        guard let hit = rowFrames.first(where: { $0.key != tab.id && $0.value.contains(point) })?.key else {
            lastTarget = nil
            return
        }
        guard hit != lastTarget, let target = store.tabs.first(where: { $0.id == hit }) else { return }
        lastTarget = hit
        store.move(tab, onto: target)
    }

    // MARK: - Bırakınca

    func end(_ tab: BrowserTab, at location: CGPoint, store: BrowserStore, cancelled: Bool = false) {
        guard tabID == tab.id, monitor != nil else { return }
        stopMonitoring()

        if isOutside {
            if !cancelled, let side = store.splitDropSide, webFrame.contains(location) {
                // Kopya seçilen yarının ortasına süzülüp erirken sayfa o yarıya açılır.
                let half = side == .leading
                    ? CGRect(x: webFrame.minX, y: webFrame.minY, width: webFrame.width / 2, height: webFrame.height)
                    : CGRect(x: webFrame.midX, y: webFrame.minY, width: webFrame.width / 2, height: webFrame.height)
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
        } else if !cancelled, let folder = targetFolder {
            store.moveTab(tab, toFolder: folder)
        } else if !cancelled, let group = targetGroup {
            store.moveTab(tab, toGroup: group)
        }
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

// MARK: - Satırlar

extension View {
    /// Kenar çubuğundaki sekme satırı ya da favori karosu sürüklenebilir olur.
    func sidebarDraggable(_ tab: BrowserTab, cornerRadius: CGFloat = Theme.rowRadius) -> some View {
        modifier(SidebarDraggable(tab: tab, cornerRadius: cornerRadius))
    }

    /// Sürüklenen sekmenin üzerine gelince yer değiştireceği satır (ör. bölünmüş görünüm satırı).
    func sidebarDropTarget(_ id: UUID) -> some View {
        modifier(SidebarFrameReporter(id: id))
    }

    /// Ayırıcı, "New Tab" ya da klasör: üzerine bırakılınca sekmenin bölümünü değiştirir.
    func sidebarZone(_ zone: SidebarDrag.Zone) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SidebarDrag.shared.zoneFrames[zone] = $0 }
            .onDisappear { SidebarDrag.shared.zoneFrames[zone] = nil }
    }
}

private struct SidebarFrameReporter: ViewModifier {
    let id: UUID
    @ViewState private var reported: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                reported = frame
                SidebarDrag.shared.rowFrames[id] = frame
            }
            .onDisappear {
                // Sekme listeden karoya geçerken yeni görünüm önce kendi yerini yazmış olabilir; onu silme.
                if SidebarDrag.shared.rowFrames[id] == reported { SidebarDrag.shared.rowFrames[id] = nil }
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
            .opacity(isDragged ? 0 : 1)
            .background {
                if isDragged {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(store.theme.foreground.opacity(0.06))
                }
            }
            .modifier(SidebarFrameReporter(id: tab.id))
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
