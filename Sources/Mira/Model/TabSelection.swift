import AppKit
import SwiftUI

/// Kenar çubuğunda birden çok sekme seçme: ⌘ ile tek tek, ⇧ ile aralık (Arc ve Chrome gibi).
/// Seçilenler birlikte kapatılır, sabitlenir, klasöre, gruba ya da alana taşınır ve birlikte sürüklenir.
extension BrowserStore {
    /// Seçilen sekmeler, kenar çubuğundaki sırayla.
    var markedTabs: [BrowserTab] {
        markedIDs.isEmpty ? [] : orderedTabs.filter { markedIDs.contains($0.id) }
    }

    /// Kenar çubuğunda o an görünen sıra: kapalı klasör ve grupların içindekiler aralığa girmez.
    private var visibleTabs: [BrowserTab] {
        func shown(_ tabs: [BrowserTab], _ isExpanded: Bool) -> [BrowserTab] {
            isExpanded ? tabs : tabs.filter { $0.id == selectedID }
        }
        return favoriteTabs + currentFolders.flatMap { shown(tabs(in: $0), $0.isExpanded) } + loosePinnedTabs
            + currentGroups.flatMap { shown(tabs(in: $0), $0.isExpanded) } + ungroupedTodayTabs
    }

    /// Kenar çubuğunda bir sekmeye tıklandı.
    func click(_ tab: BrowserTab, modifiers pressed: NSEvent.ModifierFlags? = nil) {
        let modifiers = pressed ?? NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if modifiers.contains(.shift) {
            markRange(to: tab)
        } else if modifiers.contains(.command) {
            toggleMark(tab)
        } else {
            clearMarks()
            select(tab)
        }
    }

    private func toggleMark(_ tab: BrowserTab) {
        var ids = markedIDs
        // İlk ⌘ tıklamada açık sekme de seçime girer; başka bölümdeyse (ör. favori) habersizce katılmaz.
        if ids.isEmpty, let current = selectedTab, current.isFavorite == tab.isFavorite, current.isPinned == tab.isPinned {
            ids.insert(current.id)
            if current.id == tab.id { setMarks(ids, anchor: tab.id); return }
        }
        if ids.remove(tab.id) == nil { ids.insert(tab.id) }
        setMarks(ids, anchor: tab.id)
    }

    private func markRange(to tab: BrowserTab) {
        let visible = visibleTabs.filter { $0.isFavorite == tab.isFavorite }
        let anchor = [markAnchor, selectedID].compactMap { $0 }.first { id in visible.contains { $0.id == id } } ?? tab.id
        guard let from = visible.firstIndex(where: { $0.id == anchor }),
              let to = visible.firstIndex(where: { $0.id == tab.id }) else { return }
        setMarks(Set(visible[min(from, to)...max(from, to)].map(\.id)), anchor: anchor)
    }

    func clearMarks() {
        guard !markedIDs.isEmpty else { return }
        setMarks([], anchor: nil)
    }

    // MARK: - Toplu işlemler

    /// Birden çok sekmeye birden uygulanan değişiklik; tek animasyonla olur ve seçimi bitirir.
    private func rearrange(_ list: [BrowserTab], _ change: (BrowserTab) -> Void) {
        withAnimation(Self.spring) {
            objectWillChange.send()
            list.forEach(change)
            pruneEmptyGroups()
            clearMarks()
        }
        list.forEach(ensureDataStore)
        scheduleSave()
    }

    func pin(_ list: [BrowserTab], _ pinned: Bool) {
        rearrange(list) { tab in
            tab.pinnedURL = pinned ? (tab.pinnedURL ?? tab.displayURL) : nil
            tab.isFavorite = false
            tab.isPinned = pinned
            tab.spaceID = currentSpaceID
            if pinned { tab.groupID = nil } else { tab.folderID = nil }
        }
        showToast("\(list.count) tabs \(pinned ? "pinned" : "unpinned")", icon: pinned ? "pin" : "pin.slash")
    }

    func move(_ list: [BrowserTab], toFolder folder: TabFolder) {
        if !folder.isExpanded { toggleFolder(folder.id) }
        rearrange(list) { tab in
            tab.pinnedURL = tab.pinnedURL ?? tab.displayURL
            tab.isFavorite = false
            tab.isPinned = true
            tab.spaceID = folder.spaceID
            tab.folderID = folder.id
            tab.groupID = nil
        }
    }

    /// Yeni klasör ya da grup açılır, sekmeler içine girer ve adı satırın içinde yazılır.
    func moveToNewFolder(_ list: [BrowserTab]) {
        createFolder()
        guard let id = renamingID, let folder = folders.first(where: { $0.id == id }) else { return }
        move(list, toFolder: folder)
    }

    func moveToNewGroup(_ list: [BrowserTab]) {
        let group = TabGroup(name: "New Group", spaceID: currentSpaceID)
        withAnimation(Self.spring) { addGroup(group) { move(list, toGroup: group) } }
        beginRenaming(group.id)
    }

    func move(_ list: [BrowserTab], toGroup group: TabGroup) {
        if !group.isExpanded { toggleGroup(group.id) }
        rearrange(list) { tab in
            tab.isFavorite = false
            tab.isPinned = false
            tab.pinnedURL = nil
            tab.folderID = nil
            tab.spaceID = group.spaceID
            tab.groupID = group.id
        }
    }

    func move(_ list: [BrowserTab], toSpace space: Space) {
        leaveSelection(of: list)
        rearrange(list) { tab in
            tab.isFavorite = false
            if !tab.isPinned { tab.pinnedURL = nil }
            tab.folderID = nil
            tab.groupID = nil
            tab.spaceID = space.id
        }
        showToast("Moved \(list.count) tabs to \(space.name)", icon: space.icon)
    }

    func copyLinks(of list: [BrowserTab]) {
        let links = list.compactMap(\.displayURL).map { LinkCleaner.forSharing($0).absoluteString }
        guard !links.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
        showToast(links.count == 1 ? "Link copied" : "Copied \(links.count) links", icon: "link")
    }

    /// İki seçili sekmeyi yan yana açar.
    func openSplit(_ first: BrowserTab, _ second: BrowserTab) {
        if selectedID == second.id { openSplit(with: first); return }
        if selectedID != first.id { select(first) }
        openSplit(with: second)
    }

    /// Seçimden biri sürüklenip bırakıldı: ötekiler de aynı bölüme, sıraları bozulmadan yanına gelir.
    func gatherMarks(around tab: BrowserTab) {
        guard markedIDs.count > 1, markedIDs.contains(tab.id) else { return }
        let block = dragOrder.compactMap { id in tabs.first { $0.id == id } }
        guard block.contains(where: { $0 === tab }) else { return }
        let ids = Set(block.map(\.id))
        rearrange(block.filter { $0 !== tab }) { other in
            other.isFavorite = tab.isFavorite
            other.isPinned = tab.isPinned
            other.folderID = tab.folderID
            other.groupID = tab.groupID
            other.spaceID = tab.spaceID
            other.pinnedURL = tab.isFavorite || tab.isPinned ? (other.pinnedURL ?? other.displayURL) : nil
        }
        withAnimation(Self.spring) {
            let before = tabs.prefix { $0 !== tab }.filter { !ids.contains($0.id) }
            let after = tabs.drop { $0 !== tab }.filter { !ids.contains($0.id) }
            tabs = before + block + after
        }
    }
}
