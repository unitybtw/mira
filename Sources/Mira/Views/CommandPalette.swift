import SwiftUI

/// Arc'taki Komut Çubuğu: adres, arama, açık sekmeler ve eylemler tek kutuda.
/// Sonuçları `PaletteResults` kurar; bu görünüm yalnızca çizer ve klavyeyi yönetir.
struct CommandPalette: View {
    /// Hangi açılışa ait olduğu. Kapanırken ekranda kalan eski çubuk tuşlara ve önerilere karışmaz.
    let session: Int
    /// Pencereye sığan en büyük liste yüksekliği.
    var maxListHeight: CGFloat = 440

    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var suggestions = SearchSuggestions.shared
    @ViewState private var query = ""
    @ViewState private var content = PaletteContent()
    @ViewState private var icon = "magnifyingglass"
    /// Vurgulanan satır; boş kutuda -1.
    @ViewState private var highlighted = -1
    /// Kartın açık kısmının boyu. Kart, cam ve içerik hep bu tek değerle hareket eder.
    @ViewState private var listHeight: CGFloat = 0
    /// Boş kutuda ↓ ile açık sekmeler ve komutlar gösterilir; yoksa yalnızca küçük arama hapı.
    @ViewState private var showsDefaults = false
    @ViewState private var scrollPosition = ScrollPosition(edge: .top)
    /// Listenin o anki kaydırma yeri. Değişince görünüm yeniden çizilmesin diye kutuda durur.
    @ViewState private var scrollOffset = Box()
    /// Son yazıda ya da klavye hareketinde imlecin yeri: fare kıpırdamadan, altına gelen satır vurguyu kapmaz.
    @ViewState private var parkedMouse: CGPoint? = NSEvent.mouseLocation
    @ViewState private var shrinkTask: Task<Void, Never>?
    @FocusState private var isFocused: Bool

    private final class Box { var value: CGFloat = 0 }

    private static let cardSpring = Animation.spring(response: 0.32, dampingFraction: 0.9)
    private static let highlightSpring = Animation.spring(response: 0.2, dampingFraction: 0.92)

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isExpanded: Bool { !text.isEmpty || showsDefaults }
    private var isCurrent: Bool { store.isPaletteVisible && store.paletteSession == session }
    private var isCurrentAddress: Bool {
        store.paletteEditsCurrentTab && !query.isEmpty && query == store.selectedTab?.displayURL?.absoluteString
    }
    private var highlightedItem: PaletteItem? {
        isExpanded && content.items.indices.contains(highlighted) ? content.items[highlighted] : nil
    }

    /// İmlecin arkasında soluk görünen devamı: "you" → "tube.com".
    private var ghost: String {
        guard let completion = highlightedItem?.completion, highlightedItem?.emphasizesCompletion == true,
              !query.isEmpty, query.count < 60, completion.count > query.count,
              completion.lowercased().hasPrefix(query.lowercased()) else { return "" }
        return String(completion.dropFirst(query.count))
    }

    // MARK: - Görünüm

    var body: some View {
        VStack(spacing: 0) {
            field
            results
        }
        .frame(maxWidth: 620)
        .glassBackground(cornerRadius: listHeight > 0 ? 20 : 26)
        .shadow(color: .black.opacity(Theme.usesGlass ? 0.13 : 0.1), radius: 26, y: 12)
        .onAppear(perform: start)
        .onDisappear {
            shrinkTask?.cancel()
            // Çubuk bu arada yeniden açıldıysa öneriler artık ona ait.
            if !store.isPaletteVisible { suggestions.reset() }
        }
        .onChange(of: query) { queryChanged() }
        .onChange(of: suggestions.results) {
            guard isCurrent, isExpanded, !isCurrentAddress else { return }
            rebuild(keepsHighlight: true)
        }
        // Vurgulanan satır geçmişten ya da yer imlerinden bir siteyse sayfa şimdiden yüklenmeye başlar.
        .onChange(of: highlightedItem?.id) { updatePrerender() }
        // Çubuk açıkken ⌘1, ⌃⇥ gibi kısayollarla sekme değişirse çubuk yeni sayfanın üstünde kalmasın.
        .onChange(of: store.selectedTab?.id) { if isCurrent, store.selectedTab != nil { store.hidePalette() } }
    }

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .contentTransition(.symbolEffect(.replace.downUp))
                .animation(.snappy(duration: 0.2), value: icon)
                .frame(width: 18)
            TextField("", text: $query)
                .placeholder("Search, enter an address or type a command…", isShown: query.isEmpty)
                .textFieldStyle(.plain)
                .font(.system(size: 16.5))
                .focused($isFocused)
                .background(alignment: .leading) {
                    if !ghost.isEmpty {
                        (Text(query).foregroundStyle(.clear) + Text(ghost).foregroundStyle(.tertiary))
                            .font(.system(size: 16.5))
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onSubmit { run(highlightedItem) }
                .onKeyPress(.downArrow) { moveHighlight(1) }
                .onKeyPress(.upArrow) { moveHighlight(-1) }
                .onKeyPress(.tab) { complete(); return .handled }
                .onKeyPress(.rightArrow) {
                    // → yalnızca imleç yazının sonundayken tamamlar; ortadayken normal ilerler.
                    guard !ghost.isEmpty, let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "MiraMain" }),
                          let editor = window.firstResponder as? NSTextView,
                          editor.selectedRange() == NSRange(location: (editor.string as NSString).length, length: 0) else { return .ignored }
                    complete()
                    return .handled
                }
                .onKeyPress(.escape) {
                    if showsDefaults && text.isEmpty { collapseDefaults() } else { store.hidePalette() }
                    return .handled
                }
            Button(action: showDefaults) {
                HStack(spacing: 4) {
                    KeyCap("↓")
                    Text("tabs")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isExpanded ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isExpanded)
            .allowsHitTesting(!isExpanded)
            .accessibilityLabel("Show recent tabs")
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(content.lines) { line in
                    switch line {
                    case .header(_, let title):
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 10)
                            .padding(.bottom, 5)
                            .frame(height: PaletteContent.headerHeight, alignment: .bottomLeading)
                            .accessibilityAddTraits(.isHeader)
                    case .row(let index, let item):
                        PaletteRow(item: item, typed: text, isHighlighted: index == highlighted)
                            .equatable()
                            .onTapGesture { run(item) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(index == highlighted ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { run(item) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Vurgu tek bir parçadır ve satırdan satıra kayar.
            .background(alignment: .topLeading) {
                if content.tops.indices.contains(highlighted) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(.primary.opacity(0.08))
                        .frame(height: PaletteContent.rowHeight)
                        .offset(y: content.tops[highlighted])
                }
            }
            .onContinuousHover { phase in
                guard case .active(let point) = phase else { return }
                hover(at: point.y)
            }
            .padding(PaletteContent.inset)
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { scrollOffset.value = $1 }
        .scrollIndicators(.never)
        .onChange(of: query) { scrollPosition.scrollTo(edge: .top) }
        // Liste en baştan son boyundadır; kart açıldıkça yalnızca görünen kısmı uzar, satırlar yerinden oynamaz.
        .frame(height: min(max(content.height, 1), maxListHeight), alignment: .top)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.08)).frame(height: 1) }
        .frame(height: listHeight, alignment: .top)
        .clipped()
        .opacity(listHeight > 0 ? 1 : 0)
        .allowsHitTesting(isExpanded)
    }

    // MARK: - İçerik

    private func start() {
        suggestions.reset()
        parkedMouse = NSEvent.mouseLocation
        if store.paletteEditsCurrentTab { query = store.selectedTab?.displayURL?.absoluteString ?? "" }
        if !text.isEmpty {
            rebuild()
            listHeight = targetHeight
        }
        Task { @MainActor in isFocused = true }
    }

    private func queryChanged() {
        guard isCurrent else { return }
        parkedMouse = NSEvent.mouseLocation
        if !query.isEmpty { showsDefaults = false }
        guard isExpanded else {
            suggestions.reset()
            collapse()
            return
        }
        // Sekmenin kendi adresi gösterilirken öneri istenmez; kullanıcı yazmaya başlayınca istenir.
        if text.isEmpty || isCurrentAddress {
            suggestions.reset()
        } else {
            // Site kısayolunda öneriler yalnızca aranan kısım için istenir ("yt kedi" → "kedi").
            let rest = SiteShortcuts.match(text)?.1 ?? ""
            suggestions.update(for: rest.isEmpty ? text : rest)
        }
        rebuild()
        // Bekleme süresi her harfte baştan başlar; sayfa yazarken değil, durunca yüklenir.
        updatePrerender()
    }

    /// Sonuçları yeniden kurar. Öneriler sonradan gelince kullanıcının seçtiği satır, yeri değişse de seçili kalır.
    private func rebuild(keepsHighlight: Bool = false) {
        let selected = keepsHighlight && highlighted > 0 ? highlightedItem?.id : nil
        content = PaletteResults(store: store, text: text, suggestions: suggestions.results, isCurrentAddress: isCurrentAddress).build()
        highlighted = selected.flatMap { id in content.items.firstIndex { $0.id == id } } ?? 0
        icon = computeIcon()
        resize()
    }

    private var targetHeight: CGFloat { content.isEmpty ? 0 : min(content.height, maxListHeight) }

    /// Büyürken hemen, küçülürken öneriler beklenirken biraz sonra: yazarken kart inip kalkmaz.
    private func resize() {
        shrinkTask?.cancel()
        let target = targetHeight
        guard target != listHeight else { return }
        if target > listHeight || !suggestions.isLoading {
            withAnimation(Self.cardSpring) { listHeight = target }
        } else {
            shrinkTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled, isExpanded else { return }
                withAnimation(Self.cardSpring) { listHeight = targetHeight }
            }
        }
    }

    /// Kart kapanırken satırlar yerinde kalır; bir sonraki açılışta zaten yeniden kurulur.
    private func collapse() {
        shrinkTask?.cancel()
        highlighted = -1
        icon = "magnifyingglass"
        withAnimation(Self.cardSpring) { listHeight = 0 }
    }

    private func showDefaults() {
        showsDefaults = true
        parkedMouse = NSEvent.mouseLocation
        rebuild()
    }

    private func collapseDefaults() {
        showsDefaults = false
        collapse()
    }

    /// Kutunun solundaki simge yazılana göre değişir: hesap, dönüştürme, saat ya da adres.
    private func computeIcon() -> String {
        switch content.items.first?.id {
        case "calc": return "equal"
        case "convert": return "arrow.left.arrow.right"
        case "clock": return "clock"
        case "shortcut": return "bolt.fill"
        default: return !text.isEmpty && URLInput.isLikelyURL(text) ? "globe" : "magnifyingglass"
        }
    }

    // MARK: - Davranış

    /// ⇥ ya da →: vurgulu öneriyi kutuya yazar (devamını yazmayı sürdürmek için).
    private func complete() {
        guard let item = highlightedItem, let completion = item.completion else { return }
        query = completion + (item.id.hasPrefix("site-") ? "" : " ")
    }

    private func updatePrerender() {
        guard isCurrent else { return }
        guard let item = highlightedItem, item.preloads, case .navigate(let url) = item.kind else {
            store.prerender(nil)
            return
        }
        store.prerender(url)
    }

    private func moveHighlight(_ delta: Int) -> KeyPress.Result {
        guard isCurrent else { return .handled }
        guard isExpanded else {
            if delta > 0 { showDefaults() }
            return .handled
        }
        let count = content.items.count
        guard count > 0 else { return .handled }
        parkedMouse = NSEvent.mouseLocation
        let next = highlighted < 0 ? (delta > 0 ? 0 : count - 1) : (highlighted + delta + count) % count
        withAnimation(Self.highlightSpring) { highlighted = next }
        revealHighlight()
        return .handled
    }

    /// Seçilen satırı kenar boşluğuyla birlikte görünür yapar. Yalnızca klavyeyle gezinirken çağrılır:
    /// fareyle seçilen satır zaten görünür, onu kaydırmak satırları imlecin altından kaçırır.
    private func revealHighlight() {
        guard content.tops.indices.contains(highlighted) else { return }
        // İlk satırda üstündeki başlık da görünsün.
        let top = highlighted == 0 ? 0 : content.tops[highlighted]
        let bottom = content.tops[highlighted] + PaletteContent.rowHeight + PaletteContent.inset * 2
        let visible = min(content.height, maxListHeight), offset = scrollOffset.value
        guard top < offset || bottom > offset + visible else { return }
        let target = top < offset ? top : bottom - visible
        // Tuşa basılı tutunca bir sonraki adım varılacak yerden hesaplanır.
        scrollOffset.value = target
        withAnimation(Self.highlightSpring) { scrollPosition.scrollTo(y: target) }
    }

    private func hover(at y: CGFloat) {
        let mouse = NSEvent.mouseLocation
        if let parked = parkedMouse {
            guard hypot(mouse.x - parked.x, mouse.y - parked.y) > 3 else { return }
            parkedMouse = nil
        }
        guard let index = content.index(at: y), index != highlighted else { return }
        withAnimation(Self.highlightSpring) { highlighted = index }
    }

    private func run(_ item: PaletteItem?) {
        // Kapanırken gelen ikinci ↵ aynı sayfayı bir daha açmasın.
        guard isCurrent else { return }
        guard let item else { store.hidePalette(); return }
        switch item.kind {
        case .navigate(let url):
            store.openFromPalette(url)
        case .tab(let tab):
            store.openFromPalette(tab)
        case .action(let perform):
            store.hidePalette()
            perform()
        }
    }
}

/// Tek sonuç satırı. Görünen bir şey değişmedikçe yeniden çizilmez.
private struct PaletteRow: View, Equatable {
    let item: PaletteItem
    let typed: String
    let isHighlighted: Bool

    nonisolated static func == (a: PaletteRow, b: PaletteRow) -> Bool {
        a.isHighlighted == b.isHighlighted && a.item.looksSame(as: b.item) && (!a.item.emphasizesCompletion || a.typed == b.typed)
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if case .tab(let tab) = item.kind {
                    FaviconView(tab: tab, size: 16)
                } else if let faviconURL = item.faviconURL {
                    // Satır başka bir siteye geçince önceki sitenin simgesi bir an bile kalmasın.
                    SiteFavicon(url: faviconURL) { symbol }.id(faviconURL).frame(width: 16, height: 16)
                } else {
                    symbol
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                title
                    .font(.system(size: 14))
                    .lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(item.hint)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize()
                .opacity(isHighlighted ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .frame(height: PaletteContent.rowHeight)
        .contentShape(Rectangle())
    }

    private var symbol: some View {
        Image(systemName: item.icon)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
    }

    /// Öneri başlıklarında yazılan kısım normal, tamamlanan kısım kalın (Chrome ve Arc gibi).
    private var title: Text {
        guard item.emphasizesCompletion else { return Text(item.title) }
        guard !typed.isEmpty, item.title.lowercased().hasPrefix(typed.lowercased()), item.title.count >= typed.count else {
            return Text(item.title).fontWeight(.semibold)
        }
        let split = item.title.index(item.title.startIndex, offsetBy: typed.count)
        return Text(item.title[..<split]) + Text(item.title[split...]).fontWeight(.semibold)
    }
}

/// Küçük tuş başlığı ("↓").
private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        Text(key)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .frame(minWidth: 16, minHeight: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.08)))
    }
}

/// Komut çubuğunun açılıp kapanışı: hafif ölçek ve solma. Cam yüzeyde bulanıklık pahalı olduğu için kullanılmaz.
struct PaletteMorph: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isActive ? 0.96 : 1, anchor: .top)
            .opacity(isActive ? 0 : 1)
            .offset(y: isActive ? -6 : 0)
    }
}

extension AnyTransition {
    static var paletteMorph: AnyTransition {
        .modifier(active: PaletteMorph(isActive: true), identity: PaletteMorph(isActive: false))
    }
}
