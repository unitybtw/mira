import SwiftUI
import UniformTypeIdentifiers

/// Arc tarzı kenar çubuğu: gezinme, adres, favoriler, alanın sekmeleri ve alan değiştirici.
struct SidebarView: View {
    @EnvironmentObject private var store: BrowserStore
    @Namespace private var selection
    @ObservedObject private var readAloud = ReadAloud.shared
    /// Kenar çubuğu biçimi (Ayarlar > Appearance) değişince boşluklar hemen yeniden hesaplanır.
    @ObservedObject private var preferences = Preferences.shared
    /// Kenara gelince açılan yüzen panel mi?
    var isFloating = false

    var body: some View {
        // Üst satır trafik ışıklarıyla aynı hizada durur.
        let offset = isFloating ? Theme.floatingInset : Theme.panelInset
        // Cam panel pencereden içeride durduğunda dolgu eksiye düşebilir; düğmeler yine ışıklarla hizalanır.
        let topPadding = max(4, store.titlebar.centerY - Theme.topBarHeight / 2 - offset)
        VStack(spacing: 0) {
            TopBar()
                .frame(height: Theme.topBarHeight)
                .padding(.top, topPadding)
                .padding(.leading, store.titlebar.trailing + 10 - offset)
                .padding(.trailing, 8)
                .padding(.bottom, 8)

            if store.spaceDraft != nil {
                NewSpaceView()
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)
                    ))
            } else {
            VStack(spacing: 12) {
                AddressPill()

                ZStack(alignment: .top) {
                    if store.isLibraryVisible {
                        LibraryView()
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    } else {
                        VStack(spacing: 12) {
                            if !store.favoriteTabs.isEmpty {
                                FavoritesGrid(selection: selection)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                            }

                            ZStack(alignment: .top) {
                                SpaceTabsView(spaceID: store.currentSpaceID, selection: selection)
                                    .id(store.currentSpaceID)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: store.spaceTransitionEdge).combined(with: .opacity),
                                        removal: .move(edge: store.spaceTransitionEdge == .trailing ? .leading : .trailing)
                                            .combined(with: .opacity)
                                    ))
                            }
                            .frame(maxHeight: .infinity, alignment: .top)
                            .clipped()
                        }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
            }
            .padding(.horizontal, 8)
            .transition(.move(edge: .leading).combined(with: .opacity))
            }

            if store.markedIDs.count > 1, !store.isLibraryVisible {
                SelectionBar()
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if readAloud.isActive {
                ReadAloudPlayer()
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let playing = store.nowPlayingTab, !store.isNowPlayingHidden {
                MiniPlayer(tab: playing)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            SpaceSwitcher()
                .padding(.horizontal, 10)
                .frame(height: 40)
        }
        .frame(width: store.sidebarWidth)
        .foregroundStyle(store.theme.foreground)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SidebarDrag.shared.sidebarFrame = $0 }
        .background(WindowDragArea())
        // Alan geçişlerinde içerik panelin dışına (web kartının üstüne) taşmasın.
        .clipShape(RoundedRectangle(cornerRadius: Theme.sidebarIsGlass || isFloating ? Theme.panelRadius : 0, style: .continuous))
        .overlay(alignment: .trailing) {
            if !isFloating { SidebarResizeHandle() }
        }
    }
}

/// Kenar çubuğunun sağ kenarından sürükleyerek genişliğini değiştirir.
private struct SidebarResizeHandle: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Color.clear
            .frame(width: Theme.sidebarIsGlass ? 8 : 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .offset(x: Theme.sidebarIsGlass ? Theme.panelInset - 2 : 0)
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in store.setSidebarWidth(value.location.x - Theme.panelInset) }
                    .onEnded { _ in store.scheduleSave() }
            )
            .onTapGesture(count: 2) {
                withAnimation(BrowserStore.spring) { store.setSidebarWidth(Theme.sidebarWidth) }
                store.scheduleSave()
            }
    }
}

// MARK: - Üst çubuk

private struct TopBar: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        HStack(spacing: 2) {
            IconButton(systemName: "sidebar.left", help: "Sidebar (⌘S)") { store.toggleSidebar() }
            ExtensionsButton()
            Spacer()
            if let tab = store.selectedTab {
                NavigationButtons(tab: tab)
            }
        }
        .background(WindowDragArea())
    }
}

/// Boş alandan sürükleyince pencereyi taşır.
struct WindowDragArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}

private struct NavigationButtons: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: 2) {
            IconButton(systemName: "arrow.left", help: "Back (⌘[), hold for history") { tab.goBack() }
                .overlay { HistoryStepsMenu(tab: tab, back: true, isEnabled: tab.canStepBack) }
                .opacity(tab.canStepBack ? 1 : 0.35)
                .disabled(!tab.canStepBack)
            IconButton(systemName: "arrow.right", help: "Forward (⌘]), hold for history") { tab.goForward() }
                .overlay { HistoryStepsMenu(tab: tab, back: false, isEnabled: tab.canGoForward) }
                .opacity(tab.canGoForward ? 1 : 0.35)
                .disabled(!tab.canGoForward)
            IconButton(systemName: tab.isLoading ? "xmark" : "arrow.clockwise", help: "Reload (⌘R)") {
                tab.isLoading ? tab.stopLoading() : tab.reload()
            }
            .contentTransition(.symbolEffect(.replace))
        }
    }
}

// MARK: - Adres

private struct AddressPill: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var bookmarks = BookmarkStore.shared
    @ObservedObject private var translator = PageTranslator.shared
    @AppStorage("mira.translate.offer") private var offersTranslation = true
    @ViewState private var isHovered = false
    @ViewState private var didCopy = false
    @ViewState private var showsSiteInfo = false

    var body: some View {
        let theme = store.theme
        HStack(spacing: 6) {
            if let tab = store.selectedTab, tab.displayURL != nil {
                SiteInfoButton(tab: tab, isPresented: $showsSiteInfo)
                    .padding(.leading, -5)
                    .transition(.opacity)
            }
            Button { store.showPalette(editCurrentTab: true) } label: {
                HStack(spacing: 6) {
                    if let tab = store.selectedTab {
                        AddressText(tab: tab)
                    } else {
                        Text("Search or enter address").foregroundStyle(theme.secondaryForeground)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered, store.selectedTab?.displayURL != nil {
                Button {
                    store.copyLink(of: store.selectedTab)
                    withAnimation(.snappy) { didCopy = true }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.4))
                        withAnimation(.snappy) { didCopy = false }
                    }
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "link")
                        .font(.system(size: 11, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .tooltip("Copy link (⇧⌘C)")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }

            // Okuma modu: sayfa makaleye benziyorsa görünür (Safari'deki gibi).
            if let tab = store.selectedTab {
                ReaderButton(tab: tab)
            }

            if let tab = store.selectedTab {
                BoostButton(tab: tab, isPillHovered: isHovered)
            }

            if isHovered || store.isSharePresented, store.selectedTab?.displayURL != nil {
                Button { store.share(store.selectedTab) } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .offset(y: -1)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .tooltip("Share and QR code (⇧⌘U)")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }

            // Çeviri: sayfa başka dildeyse (ve ayar açıksa) ya da çevrilmişse görünür (Safari'deki gibi).
            if let tab = store.selectedTab, (offersTranslation && translator.canTranslate(tab)) || translator.phase(of: tab) != .idle {
                TranslateButton(tab: tab)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }

            // Yer imi: kayıtlıysa hep görünür, değilse üzerine gelince.
            let isBookmarked = bookmarks.isBookmarked(store.selectedTab?.displayURL)
            if store.selectedTab?.displayURL != nil, isHovered || isBookmarked {
                Button { withAnimation(.snappy) { store.toggleBookmark(store.selectedTab) } } label: {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isBookmarked ? theme.accent : theme.foreground)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .tooltip(isBookmarked ? "Remove bookmark (⌃⌘B)" : "Bookmark (⌃⌘B)")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 11)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(theme.fieldFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(theme.hoverFill)
                        .opacity(isHovered ? 1 : 0)
                )
        )
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
        .tooltip("Address bar (⌘L)")
        // Panel adres çubuğunun altına açılır (Safari ve Chrome gibi); pencerenin dışına taşmaz.
        .popover(isPresented: $showsSiteInfo, attachmentAnchor: .point(UnitPoint(x: 0.74, y: 1)), arrowEdge: .bottom) {
            if let tab = store.selectedTab {
                SiteInfoPanel(tab: tab)
                    .environmentObject(store)
            }
        }
        .popover(isPresented: $store.isSharePresented, attachmentAnchor: .point(UnitPoint(x: 0.74, y: 1)), arrowEdge: .bottom) {
            if let tab = store.selectedTab, let url = tab.displayURL {
                ShareView(url: LinkCleaner.forSharing(url), title: tab.title)
                    .environmentObject(store)
            }
        }
        .onChange(of: store.selectedID) {
            showsSiteInfo = false
            store.isSharePresented = false
        }
    }
}

/// Adres çubuğundaki Boost düğmesi: Boost'lu sitede renkli, değilse üzerine gelince görünür.
private struct BoostButton: View {
    @ObservedObject var tab: BrowserTab
    let isPillHovered: Bool
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var styles = SiteStyles.shared

    var body: some View {
        let host = tab.displayURL?.host() ?? ""
        let boost = styles.boost(for: host)
        let isBoosted = boost.isActive && boost.isEnabled
        let isOpen = store.boostTabID == tab.id
        if !host.isEmpty, isPillHovered || isBoosted || isOpen {
            Button { store.toggleBoost(tab) } label: {
                ZStack {
                    if isBoosted {
                        Image(systemName: "paintbrush.pointed.fill")
                            .foregroundStyle(AngularGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple, .pink], center: .center))
                    } else {
                        Image(systemName: isOpen ? "paintbrush.pointed.fill" : "paintbrush.pointed")
                            .foregroundStyle(isOpen ? store.theme.accent : store.theme.foreground)
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .tooltip("Boost: customize this site (⇧⌘B)")
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }
}

/// Adres çubuğundaki okuma modu düğmesi: makale sayfalarında belirir, açıkken vurgulanır.
private struct ReaderButton: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let isOn = tab.reader != nil
        if tab.isReaderAvailable || isOn {
            Button { store.toggleReader(tab) } label: {
                Image(systemName: isOn ? "doc.plaintext.fill" : "doc.plaintext")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn ? store.theme.accent : store.theme.foreground)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .tooltip(isOn ? "Exit reader mode (⇧⌘R)" : "Reader mode (⇧⌘R)")
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }
}

private struct AddressText: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let url = tab.displayURL
        let host = SiteIdentity.display(url)
        Text(host ?? "Search or enter address")
            .lineLimit(1)
            // Uzun adın sonu görünür: "paypal.com.guvenlik.ornek.com" kime ait olduğunu sonunda söyler.
            .truncationMode(.head)
            .foregroundStyle(host == nil ? store.theme.secondaryForeground : store.theme.foreground)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: host)
    }
}

// MARK: - Favoriler

private struct FavoritesGrid: View {
    let selection: Namespace.ID
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(store.favoriteTabs) { tab in
                FavoriteTile(tab: tab, selection: selection)
                    .sidebarDraggable(tab, cornerRadius: 12)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
    }
}

private struct FavoriteTile: View {
    @ObservedObject var tab: BrowserTab
    let selection: Namespace.ID
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        let isSelected = store.selectedID == tab.id
        FaviconView(tab: tab, size: 20)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isHovered ? theme.hoverFill : theme.tileFill)
                    MarkedFill(tab: tab, cornerRadius: 12)
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.selectedFill)
                            .shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5)
                            .matchedGeometryEffect(id: "selection", in: selection)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if let badge = tab.notificationBadge {
                    NotificationBadge(text: badge, compact: true)
                        .offset(x: 3, y: -3)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                } else if tab.isMuted || tab.media?.isAudible == true {
                    Image(systemName: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(theme.secondaryForeground)
                        .padding(5)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { store.click(tab) }
            .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
            .tooltip(tab.title)
            .contextMenu { TabContextMenu(tab: tab) }
    }
}

// MARK: - Alan sekmeleri

private struct SpaceTabsView: View {
    /// Çizilen alan sabittir: geçerli alandan okunsaydı, kayıp giden eski liste yeni alanın sekmelerini gösterirdi.
    let spaceID: UUID
    let selection: Namespace.ID
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let theme = store.theme
        let today = store.todayTabs(in: spaceID)
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SpaceHeader(space: store.spaces.first { $0.id == spaceID } ?? store.currentSpace)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 2)

                ForEach(store.folders(in: spaceID)) { folder in
                    FolderRow(folder: folder)
                    let inside = store.tabs(in: folder)
                    let visible = folder.isExpanded ? inside : inside.filter { $0.id == store.selectedID }
                    ForEach(RowItem.rows(for: visible, split: store.split)) { item in
                        rowView(item)
                            .padding(.leading, 14)
                            // Klasör açılıp kapanırken satırlar klasörün üstüne binmeden belirir/kaybolur.
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(y: -6)),
                                removal: .opacity
                            ))
                    }
                }

                ForEach(RowItem.rows(for: store.loosePinnedTabs(in: spaceID), split: store.split)) { item in
                    rowView(item)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                TodayDivider(
                    tabCount: today.count,
                    spaceID: spaceID,
                    theme: theme,
                    organize: { TabOrganizer.shared.organize(in: store) },
                    clear: { store.clearTodayTabs() }
                )
                .sidebarZone(.pin)

                OrganizerStatusBanner(spaceID: spaceID)

                NewTabRow()
                    .sidebarZone(.unpin)

                ForEach(store.groups(in: spaceID)) { group in
                    TabGroupRow(group: group)
                        .transition(.asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity
                        ))
                    let inside = store.tabs(in: group)
                    let visible = group.isExpanded ? inside : inside.filter { $0.id == store.selectedID }
                    ForEach(RowItem.rows(for: visible, split: store.split)) { item in
                        rowView(item)
                            .padding(.leading, 14)
                            .overlay(alignment: .leading) {
                                Rectangle()
                                    .fill(theme.foreground.opacity(0.12))
                                    .frame(width: 1.5)
                                    .padding(.leading, 17)
                                    .padding(.vertical, 3)
                            }
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(y: -6)),
                                removal: .opacity
                            ))
                    }
                }

                ForEach(RowItem.rows(for: store.ungroupedTodayTabs(in: spaceID), split: store.split)) { item in
                    rowView(item)
                        .transition(.asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .leading))
                        ))
                }
            }
            .padding(.bottom, 12)
            .background(SidebarAutoScroll())
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder
    private func rowView(_ item: RowItem) -> some View {
        switch item {
        case .single(let tab):
            TabRow(tab: tab, selection: selection)
                .sidebarDraggable(tab)
        case .pair(let leading, let trailing):
            SplitTabRow(leading: leading, trailing: trailing, selection: selection)
                .sidebarDropTarget(leading.id)
        }
    }
}

/// Sabit sekme klasörü: tıklayınca açılır/kapanır, üzerine sekme bırakılabilir.
private struct FolderRow: View {
    let folder: TabFolder
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false
    @ObservedObject private var drag = SidebarDrag.shared
    @ObservedObject private var organizer = TabOrganizer.shared

    private var isRenaming: Bool { store.renamingID == folder.id }
    private var isTargeted: Bool { drag.targetFolder == folder.id }
    private var isNamingWithAI: Bool { organizer.namingID == folder.id }

    var body: some View {
        let theme = store.theme
        HStack(spacing: 10) {
            Image(systemName: isNamingWithAI ? "sparkles" : (folder.isExpanded ? "folder" : "folder.fill"))
                .font(.system(size: 13))
                .frame(width: 16)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: isNamingWithAI)
            if isRenaming {
                InlineNameField(id: folder.id, initial: folder.name, size: 13, weight: .regular)
            } else {
                FadingText(text: isNamingWithAI ? "Naming…" : folder.name)
            }
            if !folder.isExpanded && !isRenaming {
                Text("\(store.tabs(in: folder).count)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryForeground)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isHovered || isTargeted ? theme.hoverFill : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .strokeBorder(theme.foreground.opacity(isTargeted ? 0.35 : 0), lineWidth: 1)
        )
        .contentShape(Rectangle())
        // Çift tık algısı tek tıkı geciktirirdi; yeniden adlandırma sağ tık menüsünde.
        .onTapGesture { if !isRenaming { store.toggleFolder(folder.id) } }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .scaleEffect(isTargeted ? 1.02 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
        .sidebarZone(.folder(folder.id))
        .contextMenu {
            Button(folder.isExpanded ? "Collapse" : "Expand") { store.toggleFolder(folder.id) }
            Button("Rename…") { store.renameFolder(folder.id) }
            if !store.tabs(in: folder).isEmpty {
                Button("Name with AI") { TabOrganizer.shared.renameFolder(folder, in: store) }
            }
            Divider()
            Button("Delete Folder") { store.deleteFolder(folder.id) }
        }
    }
}

/// Bugünün sekmelerindeki yapay zekâ grubu: daraltılıp genişletilebilir, sürükle-bırak kabul eder.
private struct TabGroupRow: View {
    let group: TabGroup
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false
    @ObservedObject private var drag = SidebarDrag.shared
    @ObservedObject private var organizer = TabOrganizer.shared

    private var isRenaming: Bool { store.renamingID == group.id }
    private var isTargeted: Bool { drag.targetGroup == group.id }
    private var isNamingWithAI: Bool { organizer.namingID == group.id }

    var body: some View {
        let theme = store.theme
        let count = store.tabs(in: group).count
        HStack(spacing: 8) {
            Image(systemName: isNamingWithAI ? "sparkles" : group.icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isNamingWithAI ? theme.accent : theme.secondaryForeground)
                .frame(width: 16)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: isNamingWithAI)
            if isRenaming {
                InlineNameField(id: group.id, initial: group.name, size: 12.5, weight: .medium)
            } else {
                FadingText(text: isNamingWithAI ? "Naming…" : group.name, weight: .medium)
                    .foregroundStyle(theme.foreground.opacity(0.9))
            }
            if !isRenaming {
                if isHovered {
                    RowButton(systemName: "rectangle.on.rectangle.slash", help: "Ungroup (keep tabs)") {
                        store.ungroup(group.id)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                } else {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondaryForeground)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Capsule().fill(theme.foreground.opacity(group.isExpanded ? 0.06 : 0.12)))
                        .transition(.opacity)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.secondaryForeground)
                    .rotationEffect(.degrees(group.isExpanded ? 90 : 0))
                    .animation(BrowserStore.snappy, value: group.isExpanded)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isHovered || isTargeted ? theme.hoverFill : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .strokeBorder(theme.foreground.opacity(isTargeted ? 0.35 : 0), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { if !isRenaming { store.toggleGroup(group.id) } }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .scaleEffect(isTargeted ? 1.02 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
        .sidebarZone(.group(group.id))
        .contextMenu {
            Button(group.isExpanded ? "Collapse" : "Expand") { store.toggleGroup(group.id) }
            Button("Rename…") { store.renameGroup(group.id) }
            Button("Name with AI") { TabOrganizer.shared.renameGroup(group, in: store) }
            Divider()
            Button("Pin as Folder") { store.pinGroupAsFolder(group.id) }
            Button("Ungroup") { store.ungroup(group.id) }
            Divider()
            Button(count == 1 ? "Close Group" : "Close Group (\(count) tabs)") { store.closeGroup(group.id) }
        }
    }
}

/// Kenar çubuğunda satırın içinde ad düzenleme (Arc gibi): açılınca yazı seçili gelir,
/// Return kaydeder, Esc vazgeçer, başka yere tıklamak da kaydeder.
private struct InlineNameField: View {
    let id: UUID
    let initial: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .placeholder("Name", isShown: text.isEmpty)
            .textFieldStyle(.plain)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(store.theme.foreground)
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(store.theme.fieldFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(store.theme.foreground.opacity(0.25), lineWidth: 1)
            )
            .padding(.leading, -6)
            .focused($focused)
            .onSubmit { store.commitRename(id, to: text) }
            .onExitCommand { store.cancelRename() }
            .onChange(of: focused) { if !focused { store.commitRename(id, to: text) } }
            .onAppear {
                text = initial
                DispatchQueue.main.async {
                    focused = true
                    // Yazının tamamı seçili gelsin: hemen yeni ad yazılabilir.
                    DispatchQueue.main.async { NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: nil) }
                }
            }
            .transition(.opacity)
    }
}

/// Bölünmüş görünümdeki iki sekme, Arc'taki gibi kenar çubuğunda tek satırda durur.
private enum RowItem: Identifiable {
    case single(BrowserTab)
    case pair(BrowserTab, BrowserTab)

    var id: UUID {
        switch self {
        case .single(let tab): tab.id
        case .pair(let leading, _): leading.id
        }
    }

    static func rows(for tabs: [BrowserTab], split: SplitPair?) -> [RowItem] {
        guard let split,
              let leading = tabs.first(where: { $0.id == split.leading }),
              let trailing = tabs.first(where: { $0.id == split.trailing }) else {
            return tabs.map { .single($0) }
        }
        var rows: [RowItem] = []
        var placed = false
        for tab in tabs {
            if split.contains(tab.id) {
                if !placed { rows.append(.pair(leading, trailing)); placed = true }
            } else {
                rows.append(.single(tab))
            }
        }
        return rows
    }
}

private struct SplitTabRow: View {
    @ObservedObject var leading: BrowserTab
    @ObservedObject var trailing: BrowserTab
    let selection: Namespace.ID
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        let isSelected = store.selectedID == leading.id || store.selectedID == trailing.id
        HStack(spacing: 0) {
            half(leading, isSelected: isSelected)
            Rectangle()
                .fill(theme.foreground.opacity(0.18))
                .frame(width: 1, height: 16)
            half(trailing, isSelected: isSelected)
            if isHovered {
                RowButton(systemName: "rectangle.split.2x1.slash", help: "Close split view") { store.closeSplit() }
                    .padding(.trailing, 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .frame(height: 34)
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                    .fill(theme.selectedFill)
                    .shadow(color: .black.opacity(theme.isLight ? 0.06 : 0.08), radius: 1.5, y: 0.5)
                    .matchedGeometryEffect(id: "selection", in: selection)
            }
        }
    }

    private func half(_ tab: BrowserTab, isSelected: Bool) -> some View {
        let isFocused = store.selectedID == tab.id
        return HStack(spacing: 8) {
            FaviconView(tab: tab)
            if store.renamingID == tab.id {
                InlineNameField(id: tab.id, initial: tab.title)
            } else {
                FadingText(text: tab.title)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(!isSelected || isFocused ? 1 : 0.55)
        .background(MarkedFill(tab: tab, cornerRadius: Theme.rowRadius))
        .contentShape(Rectangle())
        .onTapGesture { if store.renamingID != tab.id { store.click(tab) } }
        .contextMenu { TabContextMenu(tab: tab) }
        .tooltip(tab.title)
    }
}

/// Sabit sekmelerle bugünkü sekmeler arasındaki çizgi; "Tidy" ve "Clear" üzerine gelince görünür.
private struct TodayDivider: View {
    let tabCount: Int
    let spaceID: UUID
    let theme: SpaceTheme
    let organize: () -> Void
    let clear: () -> Void
    @ObservedObject private var organizer = TabOrganizer.shared
    @ViewState private var isHovered = false

    private var isOrganizingHere: Bool { organizer.isOrganizing && organizer.organizingSpaceID == spaceID }

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(theme.foreground.opacity(0.12))
                .frame(height: 1)
            if isOrganizingHere {
                Button(action: organize) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .symbolEffect(.pulse)
                        Text("Tidying…")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.foreground.opacity(0.85))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tooltip("Stop tidying")
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else if isHovered && tabCount > 0 {
                HStack(spacing: 8) {
                    if tabCount >= 2 {
                        Button(action: organize) {
                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                Text("Tidy")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryForeground)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle(scale: 0.94))
                        .tooltip("Group today's tabs with AI (⌥⌘E)")
                    }
                    Button(action: clear) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.down")
                            Text("Clear")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryForeground)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .tooltip("Close today's tabs (⇧⌘K)")
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
        .animation(BrowserStore.snappy, value: isOrganizingHere)
    }
}

/// Sekme düzenleme sonrası geri alma şeridi ya da AI kapalıysa hızlı seçenekler.
private struct OrganizerStatusBanner: View {
    let spaceID: UUID
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var organizer = TabOrganizer.shared

    var body: some View {
        let theme = store.theme
        if let undo = organizer.undoState, undo.spaceID == spaceID {
            HStack(spacing: 6) {
                Image(systemName: undo.usedAI ? "sparkles" : "square.stack.3d.up")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.foreground.opacity(0.8))
                Text(undo.groupCount == 1 ? "1 group created" : "\(undo.groupCount) groups created")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Undo") { organizer.undo(in: store) }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(theme.selectedFill))
                Button { organizer.dismissUndo() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.secondaryForeground)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tooltip("Close")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous).fill(theme.tileFill))
            .padding(.bottom, 4)
            .transition(.asymmetric(
                insertion: .move(edge: .top).combined(with: .opacity),
                removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
            ))
        } else if let prompt = organizer.unavailablePrompt, prompt.spaceID == spaceID {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryForeground)
                        .padding(.top, 1)
                    Text(prompt.message)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.foreground.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { organizer.dismissUnavailable() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.secondaryForeground)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tooltip("Close")
                }
                HStack(spacing: 6) {
                    Button("Tidy by Site") { organizer.organizeByDomain(in: store) }
                        .buttonStyle(PressableStyle(scale: 0.95))
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.selectedFill))
                    Button("AI Settings") {
                        organizer.dismissUnavailable()
                        AISettings.openSettings()
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(theme.hoverFill))
                }
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.tileFill))
            .padding(.bottom, 4)
            .transition(.asymmetric(
                insertion: .move(edge: .top).combined(with: .opacity),
                removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
            ))
        }
    }
}

private struct SpaceHeader: View {
    let space: Space
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        HStack(spacing: 7) {
            SpaceIconButton(space: space)
            if store.renamingID == space.id {
                InlineNameField(id: space.id, initial: space.name, size: 12, weight: .semibold)
            } else {
                Text(space.name)
                    .font(.system(size: 12, weight: .semibold))
                    .onTapGesture(count: 2) { store.beginRenaming(space.id) }
            }
            if space.isIsolated {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 11))
                    .tooltip("This space uses a separate session")
            }
            Spacer()
        }
        .frame(height: 24)
        .foregroundStyle(store.theme.secondaryForeground)
        .contentShape(Rectangle())
        .contextMenu { SpaceContextMenu(space: space) }
    }
}

private struct NewTabRow: View {
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        Button { store.showPalette(editCurrentTab: false) } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .frame(width: 16)
                Text("New Tab")
                    .font(.system(size: 13))
                Spacer()
            }
            .foregroundStyle(theme.secondaryForeground)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                    .fill(isHovered ? theme.hoverFill : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
    }
}

private struct TabRow: View {
    @ObservedObject var tab: BrowserTab
    let selection: Namespace.ID
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false
    @ViewState private var rowMidY: CGFloat = 0
    @ViewState private var hoverTask: Task<Void, Never>?

    var body: some View {
        let theme = store.theme
        let isSelected = store.selectedID == tab.id
        HStack(spacing: 10) {
            FaviconView(tab: tab)
                .opacity(tab.isSleeping && !isSelected ? 0.5 : 1)
                .saturation(tab.isSleeping && !isSelected ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: tab.isSleeping)
            if store.renamingID == tab.id {
                InlineNameField(id: tab.id, initial: tab.cleanTitle)
            } else {
                FadingText(text: tab.cleanTitle)
                    .opacity(tab.isSleeping && !isSelected ? 0.6 : 1)
                    .tooltip(tab.isSleeping ? "Sleeping: memory freed, reloads when clicked" : "")
            }
            if let badge = tab.notificationBadge, !isHovered {
                NotificationBadge(text: badge)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            if store.split?.contains(tab.id) == true && !isHovered {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.secondaryForeground)
                    .tooltip("In split view")
            }
            // Kamera/mikrofon açıkken kırmızı gösterge; tıklayınca geçici olarak susturulur.
            if tab.cameraState != .none {
                CaptureButton(
                    systemName: tab.cameraState == .muted ? "video.slash.fill" : "video.fill",
                    isLive: tab.cameraState == .active,
                    help: tab.cameraState == .active ? "Turn off camera" : "Turn on camera"
                ) { tab.toggleCamera() }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            if tab.microphoneState != .none {
                CaptureButton(
                    systemName: tab.microphoneState == .muted ? "mic.slash.fill" : "mic.fill",
                    isLive: tab.microphoneState == .active,
                    help: tab.microphoneState == .active ? "Mute microphone" : "Unmute microphone"
                ) { tab.toggleMicrophone() }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            if tab.isMuted || tab.media?.isAudible == true {
                RowButton(
                    systemName: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    help: tab.isMuted ? "Unmute" : "Mute"
                ) { tab.setMuted(!tab.isMuted) }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            if isHovered && tab.isPinned && tab.isAwayFromPinnedURL {
                RowButton(systemName: "arrow.uturn.backward", help: "Go to pinned URL") { tab.returnToPinnedURL() }
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            // Sabit sekmede "−": sayfayı kapatır ama sekme yerinde kalır.
            if isHovered && (!tab.isPinned || tab.isLoaded) {
                RowButton(
                    systemName: tab.isPinned ? "minus" : "xmark",
                    help: tab.isPinned ? "Close (stays pinned)" : "Close (⌘W)"
                ) { store.close(tab) }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background {
            ZStack {
                if isHovered && !isSelected {
                    RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                        .fill(theme.hoverFill)
                        .transition(.opacity)
                }
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                        .fill(theme.selectedFill)
                        .shadow(color: .black.opacity(theme.isLight ? 0.06 : 0.08), radius: 1.5, y: 0.5)
                        .matchedGeometryEffect(id: "selection", in: selection)
                }
                MarkedFill(tab: tab, cornerRadius: Theme.rowRadius)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            hoverTask?.cancel()
            guard store.renamingID != tab.id else { return }
            store.click(tab)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("mira.window")).midY } action: { rowMidY = $0 }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
            hoverTask?.cancel()
            if hovering {
                // Kart zaten açıksa hemen bu sekmeye kayar; değilse kısa bir beklemeden sonra açılır.
                let delay = store.isShowingTabHover ? 60 : 550
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled else { return }
                    store.beginTabHover(tab.id, midY: rowMidY)
                }
            } else {
                store.endTabHover(tab.id)
            }
        }
        .contextMenu { TabContextMenu(tab: tab) }
    }
}

private struct RowButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .medium))
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(store.theme.secondaryForeground)
        .onHover { isHovered = $0 }
        .tooltip(help)
    }
}

/// Kamera/mikrofon göstergesi: canlıyken kırmızı, susturulunca soluk.
private struct CaptureButton: View {
    let systemName: String
    let isLive: Bool
    let help: String
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isLive ? Color.white : store.theme.secondaryForeground)
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isLive ? Color.red.opacity(isHovered ? 0.8 : 0.92) : store.theme.hoverFill)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .tooltip(help)
    }
}

/// Uzun başlıkları "…" yerine Arc'taki gibi sağa doğru soldurur.
private struct FadingText: View {
    let text: String
    var weight: Font.Weight = .regular

    var body: some View {
        // Metin overlay içinde: uzun başlık yerleşimi genişletmez, sadece kırpılır.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 18)
            .overlay(alignment: .leading) {
                Text(text)
                    .font(.system(size: 13, weight: weight))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .clipped()
            .mask(
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
            )
    }
}

// MARK: - Bağlam menüleri

private struct TabContextMenu: View {
    let tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        if store.markedIDs.count > 1, store.markedIDs.contains(tab.id) {
            MarkedTabsMenu(tabs: store.markedTabs)
        } else {
            single
        }
    }

    @ViewBuilder
    private var single: some View {
        Button(tab.isFavorite ? "Remove from Favorites" : "Add to Favorites") { store.toggleFavorite(tab) }
        if !tab.isFavorite {
            Button(tab.isPinned ? "Unpin" : "Pin") { store.togglePin(tab) }
        }
        if !tab.isFavorite {
            Button("Rename…") { store.renameTab(tab) }
            if tab.customTitle != nil {
                Button("Use Page Title") { store.setName(nil, of: tab) }
            }
        }
        Button("Duplicate") { store.duplicate(tab) }
        if tab.media != nil || tab.isMuted {
            Button(tab.isMuted ? "Unmute" : "Mute") { tab.setMuted(!tab.isMuted) }
        }
        if tab.id != store.selectedID, store.selectedTab != nil {
            Button("Open in Split View") { store.openSplit(with: tab) }
        }
        if store.split?.contains(tab.id) == true {
            Button("Close Split View") { store.closeSplit() }
        }
        if tab.isAwayFromPinnedURL {
            Button("Go to Pinned URL") { tab.returnToPinnedURL() }
        }
        Menu("Move to Folder") {
            ForEach(store.currentFolders.filter { $0.id != tab.folderID }) { folder in
                Button(folder.name) { store.moveTab(tab, toFolder: folder.id) }
            }
            if !store.currentFolders.isEmpty { Divider() }
            Button("New Folder…") { store.createFolder(with: tab) }
        }
        if tab.folderID != nil {
            Button("Remove from Folder") { store.removeFromFolder(tab) }
        }
        if !tab.isFavorite, !tab.isPinned {
            let otherGroups = store.currentGroups.filter { $0.id != tab.groupID }
            if !otherGroups.isEmpty {
                Menu("Move to Group") {
                    ForEach(otherGroups) { group in
                        Button(group.name) { store.moveTab(tab, toGroup: group.id) }
                    }
                }
            }
            if tab.groupID != nil {
                Button("Remove from Group") { store.removeFromGroup(tab) }
            }
        }
        Button("Copy Link") { store.copyLink(of: tab) }
        if tab.isCapturing {
            Button("Stop Camera and Microphone") { tab.stopCapture() }
        }
        if let host = tab.url?.host(), SitePermissions.shared.hosts.contains(SitePermissions.key(host)) {
            Button("Reset Site Permissions") {
                SitePermissions.shared.remove(host: host)
                store.blockerSettingsChanged()
                tab.resetZoom()
            }
        }
        if !tab.isFavorite, store.spaces.count > 1 {
            Menu("Move to Space") {
                ForEach(store.spaces.filter { $0.id != tab.spaceID }) { space in
                    Button(space.name) { store.moveTab(tab, toSpace: space.id) }
                }
            }
        }
        Divider()
        if tab.isPinned || tab.isFavorite {
            if tab.isLoaded {
                Button("Close Page") { store.close(tab) }
            }
            Button(tab.isFavorite ? "Delete Favorite" : "Delete Pinned Tab") { store.deletePinned(tab) }
        } else {
            Button("Close") { store.close(tab) }
        }
    }
}

/// Birlikte seçilen sekmelerin vurgusu: açık sekmenin dolgusundan ince bir çerçeveyle ayrılır.
private struct MarkedFill: View {
    let tab: BrowserTab
    let cornerRadius: CGFloat
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        if store.markedIDs.contains(tab.id) {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            shape.fill(Color.accentColor.opacity(0.22))
                .overlay(shape.strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1))
                .transition(.opacity)
        }
    }
}

/// Birden çok seçili sekmenin menüsü (sağ tık ve alttaki şerit).
private struct MarkedTabsMenu: View {
    let tabs: [BrowserTab]
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let allPinned = tabs.allSatisfy(\.isPinned)
        if tabs.count == 2 {
            Button("Open in Split View") { store.openSplit(tabs[0], tabs[1]) }
        }
        Button(allPinned ? "Unpin \(tabs.count) Tabs" : "Pin \(tabs.count) Tabs") { store.pin(tabs, !allPinned) }
        Menu("Move to Folder") {
            ForEach(store.currentFolders) { folder in
                Button(folder.name) { store.move(tabs, toFolder: folder) }
            }
            if !store.currentFolders.isEmpty { Divider() }
            Button("New Folder…") { store.moveToNewFolder(tabs) }
        }
        // Gruplar bugünün sekmeleri içindir; sabit sekmeler habersizce çözülmez.
        if tabs.allSatisfy({ !$0.isPinned && !$0.isFavorite }) {
            Menu("Move to Group") {
                ForEach(store.currentGroups) { group in
                    Button(group.name) { store.move(tabs, toGroup: group) }
                }
                if !store.currentGroups.isEmpty { Divider() }
                Button("New Group…") { store.moveToNewGroup(tabs) }
            }
        }
        if store.spaces.count > 1 {
            Menu("Move to Space") {
                ForEach(store.spaces.filter { $0.id != store.currentSpaceID }) { space in
                    Button(space.name) { store.move(tabs, toSpace: space) }
                }
            }
        }
        Button("Copy \(tabs.count) Links") { store.copyLinks(of: tabs) }
        Divider()
        Button("Close \(tabs.count) Tabs") { store.closeTabs(tabs) }
    }
}

/// Birden çok sekme seçiliyken kenar çubuğunun altında çıkan şerit.
private struct SelectionBar: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let theme = store.theme
        let tabs = store.markedTabs
        HStack(spacing: 2) {
            Text("\(tabs.count) selected")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .padding(.leading, 6)
            Spacer(minLength: 4)
            PlayerButton(systemName: "folder.badge.plus", help: "New folder with these tabs") { store.moveToNewFolder(tabs) }
            Menu { MarkedTabsMenu(tabs: tabs) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .tooltip("More actions")
            Button { store.closeTabs(tabs) } label: {
                Text("Close")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(theme.hoverFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.95))
            .tooltip("Close these tabs (⌘W)")
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .frame(height: 38)
        .background(theme.tileFill, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
    }
}

struct SpaceContextMenu: View {
    let space: Space
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Button("Rename…") {
            store.beginRenaming(space.id)
        }
        Menu("Theme") {
            ForEach(SpaceTheme.all) { theme in
                Button {
                    store.setTheme(theme.id, for: space.id)
                } label: {
                    if theme.id == space.themeID {
                        Label(theme.name, systemImage: "checkmark")
                    } else {
                        Text(theme.name)
                    }
                }
            }
        }
        Button("New Folder…") { store.createFolder() }
        if space.id == store.currentSpaceID, store.todayTabs.count >= 2 {
            Button("Tidy Tabs with AI") { TabOrganizer.shared.organize(in: store) }
        }
        Toggle("Separate Session (Profile)", isOn: Binding(
            get: { space.isIsolated },
            set: { store.setOwnProfile($0, for: space.id) }
        ))
        if store.spaces.count > 1 {
            Divider()
            Button("Delete Space…") { store.confirmDeleteSpace(space) }
        }
    }
}

// MARK: - Alan değiştirici

private struct SpaceSwitcher: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var presence = AIPresence.shared
    @Namespace private var indicator
    @ViewState private var isHovered = false
    @ViewState private var hoverTask: Task<Void, Never>?

    /// Kenarlardaki düğmelerin (28) ve aralarındaki boşlukların tuttuğu yer. Mira düğmesinin yeri görünmese de ayrılıdır.
    private static let reserved: CGFloat = 28 * 3 + 2 + 8 * 2
    /// Alt çubuğun yan boşlukları (SidebarView'da 10 + 10).
    private static let margins: CGFloat = 20

    /// Mira yalnızca fare alt çubuktayken ya da açık/çalışır durumdayken görünür. Kendi sabit yerinde belirip
    /// kaybolur; satıra eklenip çıkarılsaydı alan simgelerini itiyor, onları bir anda noktaya çeviriyordu.
    private var showsAI: Bool { isHovered || presence.isVisible || presence.isWorking }

    var body: some View {
        let count = CGFloat(store.spaces.count + (store.spaceDraft == nil ? 0 : 1))
        let available = store.sidebarWidth - Self.margins - Self.reserved
        // Arc'taki gibi alanlar sığarsa simge, değilse nokta. Karar yalnızca genişliğe ve alan sayısına bağlıdır.
        let showsIcons = count * 28 <= available
        let dotWidth = min(18, available / max(1, count))

        CenteredBar {
            HStack(spacing: 2) {
                LibraryButton()
                AISidebarButton()
                    .opacity(showsAI ? 1 : 0)
                    .scaleEffect(showsAI ? 1 : 0.8)
                    .animation(.spring(response: 0.28, dampingFraction: 0.85), value: showsAI)
            }

            HStack(spacing: 0) {
                ForEach(store.spaces) { space in
                    let isCurrent = space.id == store.currentSpaceID && store.spaceDraft == nil
                    Group {
                        if showsIcons {
                            SpaceIconTab(space: space, isCurrent: isCurrent, indicator: indicator)
                        } else {
                            SpaceDot(space: space, isCurrent: isCurrent, width: dotWidth, indicator: indicator)
                        }
                    }
                    .transition(.scale.combined(with: .opacity))
                }
                if store.spaceDraft != nil {
                    Circle()
                        .fill(store.theme.foreground)
                        .frame(width: 7, height: 7)
                        .matchedGeometryEffect(id: "space", in: indicator)
                        .frame(width: showsIcons ? 28 : dotWidth, height: 24)
                        .transition(.scale.combined(with: .opacity))
                }
            }

            NewItemMenu()
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            // Çıkışta kısa bir gecikme: düğme fare kenardan geçerken titremesin.
            hoverTask?.cancel()
            if hovering {
                isHovered = true
            } else {
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    isHovered = false
                }
            }
        }
    }
}

/// Sol, orta ve sağ parça. Orta parça satırın tam ortasında durur; sığmazsa yan parçalara değmeyecek kadar kayar.
/// Spacer'lı düzende orta parçanın yeri yan parçaların genişliğine bağlıydı.
private struct CenteredBar: Layout {
    private static let gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + Self.gap * 2
        return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let first = bounds.minX + sizes[0].width + Self.gap
        let last = bounds.maxX - sizes[2].width - Self.gap - sizes[1].width
        let middle = max(first, min(last, bounds.midX - sizes[1].width / 2))
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: middle, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
    }
}

private struct SpaceIconTab: View {
    let space: Space
    let isCurrent: Bool
    let indicator: Namespace.ID
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        Button { store.switchToSpace(space.id) } label: {
            SpaceIcon(icon: space.icon, size: 12.5)
                .frame(width: 26, height: 26)
                .opacity(isCurrent ? 1 : (isHovered ? 0.8 : 0.5))
                .background {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(theme.selectedFill.opacity(0.7))
                            .matchedGeometryEffect(id: "space", in: indicator)
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.hoverFill)
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(space.name)
        .contextMenu { SpaceContextMenu(space: space) }
    }
}

private struct SpaceDot: View {
    let space: Space
    let isCurrent: Bool
    /// Alan sayısı arttıkça noktalar sıklaşır, satırdan taşmaz.
    let width: CGFloat
    let indicator: Namespace.ID
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        Button { store.switchToSpace(space.id) } label: {
            ZStack {
                Circle()
                    .fill(theme.foreground.opacity(isHovered ? 0.55 : 0.32))
                    .frame(width: min(6, width * 0.6), height: min(6, width * 0.6))
                if isCurrent {
                    Circle()
                        .fill(theme.foreground)
                        .frame(width: min(7, width * 0.85), height: min(7, width * 0.85))
                        .matchedGeometryEffect(id: "space", in: indicator)
                }
            }
            .frame(width: width, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(space.name)
        .contextMenu { SpaceContextMenu(space: space) }
    }
}

// MARK: - Favicon

struct FaviconView: View {
    @ObservedObject var tab: BrowserTab
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let favicon = tab.favicon {
                Image(nsImage: favicon).resizable().interpolation(.high)
            } else {
                Image(systemName: "globe").resizable().fontWeight(.medium).opacity(0.7)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .opacity(tab.isLoading ? 0.45 : 1)
        .animation(
            tab.isLoading ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .easeOut(duration: 0.2),
            value: tab.isLoading
        )
    }
}

/// Okunmamış sayısı rozeti (kırmızı kapsül).
private struct NotificationBadge: View {
    let text: String
    var compact = false

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 4.5 : 6)
            .frame(minWidth: compact ? 16 : 18, minHeight: compact ? 16 : 18)
            .background(Color(red: 0.95, green: 0.25, blue: 0.25), in: Capsule())
            .contentTransition(.numericText())
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: text)
            .accessibilityLabel("\(text) unread")
    }
}

// MARK: - Mini oynatıcı

/// Arc'taki gibi: başka bir sekmede çalan medya kenar çubuğunun altında küçük bir oynatıcıda görünür.
private struct MiniPlayer: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        let media = tab.media
        HStack(spacing: 10) {
            artwork(media)
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                FadingText(text: media?.title ?? tab.title, weight: .medium)
                Text(media?.artist ?? SiteIdentity.display(tab.displayURL) ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryForeground)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 1) {
                if isHovered {
                    PlayerButton(systemName: "gobackward.10", help: "Back 10 seconds") { tab.seekMedia(by: -10) }
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
                PlayerButton(systemName: media?.isPlaying == true ? "pause.fill" : "play.fill",
                             help: media?.isPlaying == true ? "Pause" : "Play") { tab.toggleMediaPlaying() }
                if isHovered {
                    PlayerButton(systemName: "goforward.10", help: "Forward 10 seconds") { tab.seekMedia(by: 10) }
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
                if media?.hasAudibleVideo == true || media?.isPictureInPicture == true {
                    PlayerButton(systemName: media?.isPictureInPicture == true ? "pip.exit" : "pip.enter",
                                 help: media?.isPictureInPicture == true ? "Exit Picture in Picture" : "Picture in Picture") {
                        tab.togglePictureInPicture()
                    }
                }
                PlayerButton(systemName: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                             help: tab.isMuted ? "Unmute" : "Mute") { tab.setMuted(!tab.isMuted) }
            }
            .animation(BrowserStore.snappy, value: isHovered)
        }
        .padding(.leading, 6)
        .padding(.trailing, 4)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isHovered ? theme.hoverFill : theme.tileFill)
        )
        .overlay(alignment: .topLeading) {
            if isHovered {
                Button { store.dismissNowPlaying() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .bold))
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(theme.isLight ? Color.white : Color.black.opacity(0.6)))
                        .overlay(Circle().strokeBorder(theme.foreground.opacity(0.15), lineWidth: 0.5))
                }
                .buttonStyle(PressableStyle())
                .foregroundStyle(theme.foreground)
                .offset(x: -4, y: -4)
                .tooltip("Stop and close")
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.select(tab) }
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Go to tab")
        .contextMenu {
            Button("Go to Tab") { store.select(tab) }
            if media?.hasAudibleVideo == true || media?.isPictureInPicture == true {
                Button(media?.isPictureInPicture == true ? "Exit Picture in Picture" : "Picture in Picture") {
                    tab.togglePictureInPicture()
                }
            }
            Button("Back 10 Seconds") { tab.seekMedia(by: -10) }
            Button("Forward 10 Seconds") { tab.seekMedia(by: 10) }
            Divider()
            Button("Stop and Close") { store.dismissNowPlaying() }
        }
    }

    @ViewBuilder
    private func artwork(_ media: MediaState?) -> some View {
        if let url = media?.artworkURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    faviconTile
                }
            }
        } else {
            faviconTile
        }
    }

    private var faviconTile: some View {
        ZStack {
            store.theme.selectedFill
            FaviconView(tab: tab, size: 16)
        }
    }
}

private struct PlayerButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(store.theme.foreground)
        .onHover { isHovered = $0 }
        .tooltip(help)
    }
}
