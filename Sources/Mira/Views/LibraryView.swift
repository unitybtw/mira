import AppKit
import SwiftUI

/// Arc'taki Kitaplık: kenar çubuğunda sekmelerin yerine yer imleri, indirilenler ve arşiv.
struct LibraryView: View {
    enum Page: String, CaseIterable {
        case bookmarks = "Bookmarks", readingList = "Reading List", history = "History", downloads = "Downloads", archive = "Archive"

        var icon: String {
            switch self {
            case .bookmarks: "bookmark"
            case .readingList: "eyeglasses"
            case .history: "clock"
            case .downloads: "arrow.down.circle"
            case .archive: "archivebox"
            }
        }

        /// Seçiliyken dolu simge; gözlüğün dolu sürümü olmadığı için olduğu gibi kalır.
        var selectedIcon: String { self == .readingList ? icon : icon + ".fill" }
    }

    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var downloads = DownloadManager.shared
    @Namespace private var pageIndicator

    private var page: Page { store.libraryPage }

    var body: some View {
        let theme = store.theme
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                IconButton(systemName: "chevron.left", help: "Back to tabs", size: 24) { store.closeLibrary() }
                Text("Library")
                    .font(.system(size: 13, weight: .semibold))
                Text("· " + page.rawValue)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryForeground)
                    .contentTransition(.opacity)
                    .id(page)
                Spacer()
            }

            HStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { item in
                    Button { withAnimation(BrowserStore.snappy) { store.libraryPage = item } } label: {
                        Image(systemName: page == item ? item.selectedIcon : item.icon)
                            .font(.system(size: 12.5, weight: .medium))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background {
                                if page == item {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(theme.selectedFill)
                                        .matchedGeometryEffect(id: "page", in: pageIndicator)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tooltip(item.rawValue)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.fieldFill))

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    switch page {
                    case .bookmarks: BookmarksList()
                    case .readingList: ReadingListView()
                    case .history: HistoryList()
                    case .downloads: downloadsList
                    case .archive: archiveList
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
        }
        .foregroundStyle(theme.foreground)
    }

    @ViewBuilder
    private var downloadsList: some View {
        if downloads.items.isEmpty {
            EmptyNote(text: "No downloads in this session.")
        } else {
            ForEach(downloads.items) { item in
                DownloadRow(item: item)
            }
            if downloads.items.contains(where: { $0.state != .running && $0.state != .paused }) {
                FooterButton(title: "Clear list") { withAnimation(BrowserStore.snappy) { downloads.clearFinished() } }
            }
        }
        FooterButton(title: "Open Downloads folder") {
            NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        }
    }

    @ViewBuilder
    private var archiveList: some View {
        if store.archive.isEmpty {
            EmptyNote(text: "Closed tabs stay here. Today's tabs move here after 12 hours unused.")
        } else {
            ForEach(store.archive) { entry in
                ArchiveRow(entry: entry)
                    .transition(.opacity)
            }
            FooterButton(title: "Clear archive") { store.clearArchive() }
        }
    }
}

// MARK: - Okuma Listesi

private struct ReadingListView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var list = ReadingList.shared
    @ViewState private var showsUnreadOnly = false

    var body: some View {
        let items = list.items.filter { !showsUnreadOnly || !$0.isRead }
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                FilterChip(title: "All", isOn: !showsUnreadOnly) { showsUnreadOnly = false }
                FilterChip(title: "Unread \(list.unreadCount)", isOn: showsUnreadOnly) { showsUnreadOnly = true }
                Spacer()
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
            .animation(.snappy, value: showsUnreadOnly)

            if let tab = store.selectedTab, tab.displayURL != nil, !list.contains(tab.displayURL) {
                Button { store.addToReadingList(tab) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(store.theme.accent)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Add this page").font(.system(size: 12.5, weight: .medium))
                            Text(tab.title).font(.system(size: 11)).foregroundStyle(store.theme.secondaryForeground).lineLimit(1)
                        }
                        Spacer()
                        Text("⌥⌘L").font(.system(size: 10.5, design: .rounded)).foregroundStyle(store.theme.secondaryForeground)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous).fill(store.theme.fieldFill))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .padding(.bottom, 4)
            }

            if items.isEmpty {
                EmptyNote(text: showsUnreadOnly ? "No unread pages." : "Add pages you want to read later. A page counts as read once you open it.")
            } else {
                ForEach(items) { item in
                    ReadingRow(item: item)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if list.items.contains(where: \.isRead) {
                    FooterButton(title: "Clear read") { withAnimation(BrowserStore.snappy) { list.clearRead() } }
                }
            }
        }
        .animation(BrowserStore.snappy, value: list.items)
    }
}

private struct FilterChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: isOn ? .semibold : .regular))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(isOn ? store.theme.selectedFill : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ReadingRow: View {
    let item: ReadingItem
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                AsyncFavicon(url: item.url)
                    .frame(width: 20, height: 20)
                if !item.isRead {
                    Circle().fill(theme.accent).frame(width: 7, height: 7).offset(x: 3, y: -3)
                }
            }
            .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? item.host : item.title)
                    .font(.system(size: 12.5, weight: item.isRead ? .regular : .semibold))
                    .lineLimit(2)
                if !item.excerpt.isEmpty {
                    Text(item.excerpt)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryForeground)
                        .lineLimit(2)
                }
                Text([item.host, item.minutes.map { "\($0) min" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.secondaryForeground.opacity(0.8))
            }
            Spacer(minLength: 4)
            if isHovered {
                VStack(spacing: 2) {
                    SmallButton(systemName: item.isRead ? "circle" : "checkmark.circle",
                                help: item.isRead ? "Mark as unread" : "Mark as read") {
                        withAnimation(BrowserStore.snappy) { ReadingList.shared.setRead(item, !item.isRead) }
                    }
                    SmallButton(systemName: "xmark", help: "Remove from list") {
                        withAnimation(BrowserStore.snappy) { ReadingList.shared.remove(item) }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .opacity(item.isRead ? 0.7 : 1)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isHovered ? theme.hoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .onTapGesture { _ = store.openTab(url: item.url) }
        .tooltip(item.url.absoluteString)
        .contextMenu {
            Button("Open in New Tab") { _ = store.openTab(url: item.url) }
            Button(item.isRead ? "Mark as Unread" : "Mark as Read") { ReadingList.shared.setRead(item, !item.isRead) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
                store.showToast("Link copied", icon: "link")
            }
            Divider()
            Button("Remove from List") { withAnimation(BrowserStore.snappy) { ReadingList.shared.remove(item) } }
        }
    }
}

// MARK: - Geçmiş

private struct HistoryList: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var history = HistoryStore.shared
    @ViewState private var query = ""

    var body: some View {
        let theme = store.theme
        let entries = history.recent(matching: query, limit: 400)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryForeground)
            TextField("", text: $query)
                .placeholder("Search history", isShown: query.isEmpty)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.fieldFill))
        .padding(.bottom, 6)

        if entries.isEmpty {
            EmptyNote(text: query.isEmpty ? "History is empty. Pages you visit in private windows never appear here." : "No results.")
        }
        ForEach(Self.grouped(entries), id: \.title) { group in
            Text(group.title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryForeground)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 2)
            ForEach(group.entries) { entry in
                HistoryRow(entry: entry)
            }
        }

        if !history.recent(limit: 1).isEmpty {
            Menu {
                Button("Delete the last hour") { withAnimation(BrowserStore.snappy) { history.remove(since: Date().addingTimeInterval(-3600)) } }
                Button("Delete today") { withAnimation(BrowserStore.snappy) { history.remove(since: Calendar.current.startOfDay(for: Date())) } }
                Divider()
                Button("Delete all history", role: .destructive) { withAnimation(BrowserStore.snappy) { history.clear() } }
            } label: {
                Text("Clear history…")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryForeground)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
    }

    private struct Group { let title: String; let entries: [HistoryEntry] }

    private static func grouped(_ entries: [HistoryEntry]) -> [Group] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        var groups: [Group] = []
        for entry in entries {
            let title: String
            if calendar.isDateInToday(entry.lastVisit) { title = "Today" }
            else if calendar.isDateInYesterday(entry.lastVisit) { title = "Yesterday" }
            else { title = formatter.string(from: entry.lastVisit) }
            if groups.last?.title == title {
                groups[groups.count - 1] = Group(title: title, entries: groups[groups.count - 1].entries + [entry])
            } else {
                groups.append(Group(title: title, entries: [entry]))
            }
        }
        return groups
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let host = entry.url.host()?.replacingOccurrences(of: "www.", with: "") ?? entry.url.absoluteString
        LibraryRow(title: entry.title.isEmpty ? host : entry.title,
                   subtitle: "\(host) · \(entry.lastVisit.formatted(date: .omitted, time: .shortened))") {
            AsyncFavicon(url: entry.url)
        } trailing: {
            SmallButton(systemName: "xmark", help: "Delete from history") {
                withAnimation(BrowserStore.snappy) { HistoryStore.shared.remove(entry) }
            }
        }
        .onTapGesture { store.openTab(url: entry.url) }
        .tooltip(entry.url.absoluteString)
        .contextMenu {
            Button("Open in New Tab") { store.openTab(url: entry.url) }
            Button("Open in Private Window") { MiniWindows.shared.openPrivate(entry.url, store: store) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url.absoluteString, forType: .string)
                store.showToast("Link copied", icon: "link")
            }
            Divider()
            Button("Delete from History") { withAnimation(BrowserStore.snappy) { HistoryStore.shared.remove(entry) } }
        }
    }
}

// MARK: - Yer imleri

private struct BookmarksList: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var bookmarks = BookmarkStore.shared
    @ViewState private var query = ""
    @ViewState private var collapsed: Set<String> = []
    @ViewState private var editingID: String?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let theme = store.theme
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryForeground)
            TextField("", text: $query)
                .placeholder("Search bookmarks", isShown: query.isEmpty)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($isSearchFocused)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryForeground)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.fieldFill))
        .padding(.bottom, 6)

        if bookmarks.bookmarks.isEmpty {
            EmptyNote(text: "No bookmarks yet. To save a page, click the bookmark icon in the address bar or press ⌥⌘D.")
        } else if !query.isEmpty {
            let results = bookmarks.search(query, limit: 200)
            if results.isEmpty { EmptyNote(text: "No results.") }
            ForEach(results) { BookmarkRow(bookmark: $0, editingID: $editingID, showsFolder: true) }
        } else {
            ForEach(bookmarks.items(in: nil)) { BookmarkRow(bookmark: $0, editingID: $editingID) }
            ForEach(bookmarks.folders, id: \.self) { folder in
                FolderHeader(
                    name: folder,
                    count: bookmarks.items(in: folder).count,
                    isCollapsed: collapsed.contains(folder),
                    editingID: $editingID
                ) {
                    withAnimation(BrowserStore.snappy) {
                        if collapsed.contains(folder) { collapsed.remove(folder) } else { collapsed.insert(folder) }
                    }
                }
                if !collapsed.contains(folder) {
                    ForEach(bookmarks.items(in: folder)) {
                        BookmarkRow(bookmark: $0, editingID: $editingID).padding(.leading, 12)
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }

        Menu {
            ForEach(BookmarkStore.chromiumSources, id: \.name) { source in
                Button("From \(source.name)") { store.importBookmarks(fromChromium: source) }
            }
            Button("From HTML file (Safari, Firefox…)") { store.importBookmarksFromFile() }
            Button("Spaces and tabs from Arc…") { Task { await store.importFromArc() } }
            Divider()
            Button("Export as HTML…") { store.exportBookmarks() }
                .disabled(bookmarks.bookmarks.isEmpty)
            Button("New folder") {
                var name = "New Folder"
                var number = 2
                while bookmarks.folders.contains(name) { name = "New Folder \(number)"; number += 1 }
                bookmarks.addFolder(name)
                editingID = "folder-" + name
            }
        } label: {
            Text("Import, export…")
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryForeground)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

private struct FolderHeader: View {
    let name: String
    let count: Int
    let isCollapsed: Bool
    @Binding var editingID: String?
    let toggle: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .frame(width: 12)
            Image(systemName: isCollapsed ? "folder" : "folder.fill")
                .font(.system(size: 12))
            if editingID == "folder-" + name {
                TextField("", text: $draft)
                    .placeholder("Folder name", isShown: draft.isEmpty)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .focused($isFocused)
                    .onAppear { draft = name; isFocused = true }
                    .onSubmit { commit() }
                    .onExitCommand { editingID = nil }
                    .onChange(of: isFocused) { if !isFocused { commit() } }
            } else {
                Text(name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 11))
                    .foregroundStyle(store.theme.secondaryForeground)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .contentShape(Rectangle())
        .onTapGesture { if editingID != "folder-" + name { toggle() } }
        .contextMenu {
            Button("Rename") { editingID = "folder-" + name }
            Button("Open All in Tabs") {
                BookmarkStore.shared.items(in: name).reversed().forEach { store.openTab(url: $0.url, select: false) }
            }
            Divider()
            Button("Delete Folder (keep bookmarks)") { withAnimation(BrowserStore.snappy) { BookmarkStore.shared.removeFolder(name) } }
        }
    }

    private func commit() {
        guard editingID == "folder-" + name else { return }
        BookmarkStore.shared.renameFolder(name, to: draft)
        editingID = nil
    }
}

private struct BookmarkRow: View {
    let bookmark: Bookmark
    @Binding var editingID: String?
    var showsFolder = false
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var bookmarks = BookmarkStore.shared
    @ViewState private var draft = ""
    @FocusState private var isFocused: Bool

    private var isEditing: Bool { editingID == bookmark.id.uuidString }

    var body: some View {
        LibraryRow(title: isEditing ? "" : bookmark.displayTitle, subtitle: isEditing ? "" : subtitle) {
            AsyncFavicon(url: bookmark.url)
        } trailing: {
            if !isEditing {
                SmallButton(systemName: "xmark", help: "Delete bookmark") {
                    withAnimation(BrowserStore.snappy) { bookmarks.remove(bookmark) }
                }
            }
        }
        .overlay(alignment: .leading) {
            if isEditing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .focused($isFocused)
                    .padding(.leading, 38)
                    .padding(.trailing, 8)
                    .onAppear { draft = bookmark.displayTitle; isFocused = true }
                    .onSubmit { commit() }
                    .onExitCommand { editingID = nil }
                    .onChange(of: isFocused) { if !isFocused { commit() } }
            }
        }
        .onTapGesture { if !isEditing { store.openBookmark(bookmark) } }
        .tooltip(bookmark.url.absoluteString)
        .contextMenu {
            Button("Open in New Tab") { store.openBookmark(bookmark) }
            Button("Open in This Tab") { store.openBookmark(bookmark, inNewTab: false) }
            Divider()
            Button("Rename") { editingID = bookmark.id.uuidString }
            Menu("Move to Folder") {
                Button("No folder") { withAnimation(BrowserStore.snappy) { bookmarks.move(bookmark, to: nil) } }
                    .disabled(bookmark.folder == nil)
                ForEach(bookmarks.folders, id: \.self) { folder in
                    Button(folder) { withAnimation(BrowserStore.snappy) { bookmarks.move(bookmark, to: folder) } }
                        .disabled(bookmark.folder == folder)
                }
            }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(bookmark.url.absoluteString, forType: .string)
                store.showToast("Link copied", icon: "link")
            }
            Divider()
            Button("Delete") { withAnimation(BrowserStore.snappy) { bookmarks.remove(bookmark) } }
        }
    }

    private var subtitle: String {
        showsFolder ? [bookmark.folder, bookmark.host].compactMap { $0 }.joined(separator: " · ") : bookmark.host
    }

    private func commit() {
        guard isEditing else { return }
        bookmarks.rename(bookmark, to: draft)
        editingID = nil
    }
}

/// Yer iminin site simgesi; açık sekme olmadığı için sitenin kendi favicon'u indirilir.
private struct AsyncFavicon: View {
    let url: URL
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        SiteFavicon(url: url) {
            Image(systemName: "globe")
                .font(.system(size: 13))
                .foregroundStyle(store.theme.secondaryForeground)
        }
        .frame(width: 16, height: 16)
    }
}

private struct EmptyNote: View {
    let text: String
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(store.theme.secondaryForeground)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
    }
}

private struct FooterButton: View {
    let title: String
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(store.theme.secondaryForeground)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Kitaplık satırlarının ortak görünümü.
private struct LibraryRow<Icon: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let trailing: () -> Trailing
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            icon().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(store.theme.secondaryForeground)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isHovered { trailing() }
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(isHovered ? store.theme.hoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
    }
}

private struct DownloadRow: View {
    @ObservedObject var item: DownloadItem
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        LibraryRow(title: item.filename, subtitle: item.statusText) {
            ZStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.destination.path))
                    .resizable()
                    .opacity(isUnfinished ? 0.5 : 1)
                if isUnfinished {
                    ProgressRing(progress: item.progress, color: store.theme.foreground)
                        .opacity(item.state == .paused ? 0.5 : 1)
                }
            }
        } trailing: {
            if isUnfinished {
                HStack(spacing: 0) {
                    if item.state == .paused {
                        SmallButton(systemName: "play.fill", help: "Resume") { DownloadManager.shared.resume(item) }
                    } else if item.canPause {
                        SmallButton(systemName: "pause.fill", help: "Pause") { DownloadManager.shared.pause(item) }
                    }
                    SmallButton(systemName: "xmark", help: "Cancel") { DownloadManager.shared.cancel(item) }
                }
            } else if item.canRestart {
                SmallButton(systemName: "arrow.clockwise", help: item.hasResumePoint ? "Resume" : "Download again") {
                    DownloadManager.shared.resume(item)
                }
            } else if item.state == .finished {
                SmallButton(systemName: "magnifyingglass", help: "Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.destination])
                }
            }
        }
        .onTapGesture {
            if item.state == .finished { NSWorkspace.shared.open(item.destination) }
        }
        .contextMenu {
            if item.state == .finished {
                Button("Open") { NSWorkspace.shared.open(item.destination) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.destination]) }
            }
            if item.state == .running, item.canPause {
                Button("Pause") { DownloadManager.shared.pause(item) }
            }
            if item.canRestart {
                Button(item.hasResumePoint ? "Resume" : "Download Again") { DownloadManager.shared.resume(item) }
            }
            if isUnfinished {
                Button("Cancel") { DownloadManager.shared.cancel(item) }
            }
            Button("Remove from List") { DownloadManager.shared.remove(item) }
        }
    }

    private var isUnfinished: Bool { item.state == .running || item.state == .paused }
}

private struct ArchiveRow: View {
    let entry: ArchivedTab
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let host = entry.url.host()?.replacingOccurrences(of: "www.", with: "") ?? entry.url.absoluteString
        LibraryRow(title: entry.title.isEmpty ? host : entry.title, subtitle: "\(host) · \(Self.relative(entry.date))") {
            Image(systemName: "globe")
                .font(.system(size: 13))
                .foregroundStyle(store.theme.secondaryForeground)
        } trailing: {
            SmallButton(systemName: "xmark", help: "Delete from archive") { store.removeFromArchive(entry) }
        }
        .onTapGesture { store.restore(entry) }
        .tooltip("Reopen tab")
        .contextMenu {
            Button("Reopen") { store.restore(entry) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url.absoluteString, forType: .string)
                store.showToast("Link copied", icon: "link")
            }
            Button("Delete from Archive") { store.removeFromArchive(entry) }
        }
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.unitsStyle = .short
        return formatter
    }()

    static func relative(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "just now" : formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct SmallButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .medium))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .opacity(0.7)
        .tooltip(help)
    }
}

struct ProgressRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 2

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: progress)
        }
    }
}

/// Kenar çubuğunun altındaki Kitaplık düğmesi; indirme sürerken ilerleme halkası gösterir.
struct LibraryButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var downloads = DownloadManager.shared
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        Button { store.toggleLibrary() } label: {
            ZStack {
                if downloads.hasActiveDownloads {
                    ProgressRing(progress: downloads.activeProgress, color: theme.foreground, lineWidth: 1.5)
                        .frame(width: 18, height: 18)
                    Image(systemName: "arrow.down")
                        .font(.system(size: 9, weight: .semibold))
                } else {
                    Image(systemName: store.isLibraryVisible ? "books.vertical.fill" : "books.vertical")
                        .font(.system(size: 13))
                }
            }
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? theme.hoverFill : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(theme.foreground.opacity(0.78))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Library (⇧⌘L)")
    }
}

// MARK: - Eklentiler

/// Üst çubuktaki yapboz düğmesi: yüklü eklentiler ve eklenti yükleme.
struct ExtensionsButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var extensions = ExtensionManager.shared
    @ViewState private var isShowingList = false

    var body: some View {
        if !extensions.installed.isEmpty {
            IconButton(systemName: "puzzlepiece.extension", help: "Extensions") { isShowingList.toggle() }
                .background(PopupAnchor())
                .overlay(alignment: .topTrailing) {
                    if hasBadge {
                        Circle().fill(store.theme.foreground).frame(width: 5, height: 5).offset(x: -4, y: 5)
                    }
                }
                .popover(isPresented: $isShowingList, arrowEdge: .bottom) {
                    ExtensionList(close: { isShowingList = false }) { item in
                        isShowingList = false
                        // Liste kapandıktan sonra eklentinin kendi penceresi açılsın.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            extensions.performAction(item)
                        }
                    }
                }
                .transition(.opacity)
        }
    }

    private var hasBadge: Bool {
        extensions.installed.contains { !(extensions.action(for: $0)?.badgeText.isEmpty ?? true) }
    }
}

private struct ExtensionList: View {
    let close: () -> Void
    let perform: (InstalledExtension) -> Void
    @ObservedObject private var extensions = ExtensionManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(extensions.installed) { item in
                ExtensionListRow(item: item) { perform(item) }
            }
            Divider().padding(.vertical, 4)
            ExtensionListRow(title: "Get Extensions…", systemImage: "plus") {
                close()
                SettingsOpener.shared.open(pane: "extensions")
            }
        }
        .padding(6)
        .frame(width: 260)
    }
}

private struct ExtensionListRow: View {
    var item: InstalledExtension?
    var title: String?
    var systemImage: String?
    let action: () -> Void
    @ViewState private var isHovered = false

    init(item: InstalledExtension, action: @escaping () -> Void) {
        self.item = item
        self.action = action
    }

    init(title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let item {
                    ExtensionIcon(item: item, size: 18)
                } else if let systemImage {
                    Image(systemName: systemImage).frame(width: 18, height: 18)
                }
                Text(item?.name ?? title ?? "")
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer()
                if let item, let badge = ExtensionManager.shared.action(for: item)?.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Capsule().fill(.primary.opacity(0.1)))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(isHovered ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let item {
                if item.context.optionsPageURL != nil {
                    Button("Options") { ExtensionManager.shared.openOptions(item) }
                }
                Button("Remove") { ExtensionManager.shared.uninstall(item) }
            }
        }
    }
}

struct ExtensionIcon: View {
    let item: InstalledExtension
    let size: CGFloat

    var body: some View {
        if let image = item.icon(size: size) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: "puzzlepiece.extension").frame(width: size, height: size)
        }
    }
}

/// Eklentilerin açılır penceresinin yapboz düğmesinden çıkması için AppKit görünümü sağlar.
private struct PopupAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        ExtensionManager.shared.popupAnchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        ExtensionManager.shared.popupAnchor = view
    }
}
