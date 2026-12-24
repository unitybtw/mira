import SwiftUI

/// Arc'taki klavye kısayolları ekranı (⌘/): tüm kısayollar gruplu ve aranabilir.
struct ShortcutsSheet: View {
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var query = ""
    @FocusState private var isFocused: Bool

    struct Shortcut: Identifiable {
        let title: String
        let keys: String
        var id: String { title + keys }
    }

    struct Group: Identifiable {
        let title: String
        let icon: String
        let items: [Shortcut]
        var id: String { title }
    }

    static let groups: [Group] = [
        Group(title: "Tabs", icon: "square.on.square", items: [
            Shortcut(title: "New tab / command bar", keys: "⌘T"),
            Shortcut(title: "Address bar", keys: "⌘L"),
            Shortcut(title: "Close tab", keys: "⌘W"),
            Shortcut(title: "Reopen closed tab", keys: "⇧⌘T"),
            Shortcut(title: "Switch between tabs", keys: "⌃⇥"),
            Shortcut(title: "Next / previous tab", keys: "⌥⌘↓ ⌥⌘↑"),
            Shortcut(title: "Go to tab 1–9", keys: "⌘1…9"),
            Shortcut(title: "Select several tabs", keys: "⌘click ⇧click"),
            Shortcut(title: "Pin", keys: "⌘D"),
            Shortcut(title: "Add to favorites", keys: "⇧⌘D"),
            Shortcut(title: "Clear today's tabs", keys: "⇧⌘K"),
            Shortcut(title: "New private window", keys: "⇧⌘N"),
        ]),
        Group(title: "Page", icon: "doc.richtext", items: [
            Shortcut(title: "Reload", keys: "⌘R"),
            Shortcut(title: "Reload without cache", keys: "⌃⌘R"),
            Shortcut(title: "Back / forward", keys: "⌘[ ⌘]"),
            Shortcut(title: "Find on page", keys: "⌘F"),
            Shortcut(title: "Zoom in / out", keys: "⌘+ ⌘−"),
            Shortcut(title: "Actual size", keys: "⌘0"),
            Shortcut(title: "Reader mode", keys: "⇧⌘R"),
            Shortcut(title: "Read aloud", keys: "⌥⌘R"),
            Shortcut(title: "Translate page", keys: "⌥⌘T"),
            Shortcut(title: "Mute", keys: "⇧⌘M"),
            Shortcut(title: "Print / PDF", keys: "⌘P"),
            Shortcut(title: "Screenshot (area or full page)", keys: "⇧⌘2"),
            Shortcut(title: "Open file", keys: "⌘O"),
            Shortcut(title: "Web inspector", keys: "⌥⌘I"),
        ]),
        Group(title: "Appearance and Site", icon: "paintbrush.pointed", items: [
            Shortcut(title: "Boost", keys: "⇧⌘B"),
            Shortcut(title: "Dark mode on this site", keys: "⌥⌘N"),
            Shortcut(title: "Hide element on page", keys: "⌥⌘X"),
            Shortcut(title: "Split view", keys: "⌃⇧="),
            Shortcut(title: "Close split view", keys: "⌃⇧−"),
            Shortcut(title: "Sidebar", keys: "⌘S"),
            Shortcut(title: "Notes and web panels", keys: "⌥⌘P"),
        ]),
        Group(title: "Save and Share", icon: "square.and.arrow.up", items: [
            Shortcut(title: "Bookmark", keys: "⌃⌘B"),
            Shortcut(title: "Add to reading list", keys: "⌥⌘L"),
            Shortcut(title: "Copy link", keys: "⇧⌘C"),
            Shortcut(title: "Copy Markdown link", keys: "⌥⇧⌘C"),
            Shortcut(title: "Share and QR code", keys: "⇧⌘U"),
            Shortcut(title: "Save page", keys: "⌥⌘S"),
            Shortcut(title: "Page source", keys: "⌥⌘U"),
        ]),
        Group(title: "Library and Spaces", icon: "books.vertical", items: [
            Shortcut(title: "Library", keys: "⇧⌘L"),
            Shortcut(title: "History", keys: "⌘Y"),
            Shortcut(title: "Downloads", keys: "⇧⌘J"),
            Shortcut(title: "Passwords", keys: "⌥⌘K"),
            Shortcut(title: "Bookmarks", keys: "⌥⌘B"),
            Shortcut(title: "New space", keys: "⌃⌘N"),
            Shortcut(title: "Next / previous space", keys: "⌥⌘→ ⌥⌘←"),
            Shortcut(title: "Go to space 1–9", keys: "⌃1…9"),
        ]),
        Group(title: "Mira AI", icon: "sparkles", items: [
            Shortcut(title: "Chat", keys: "⌘E"),
            Shortcut(title: "Agent", keys: "⇧⌘E"),
            Shortcut(title: "Tidy tabs with AI", keys: "⌥⌘E"),
            Shortcut(title: "These shortcuts", keys: "⌘/"),
        ]),
    ]

    private var filtered: [Group] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return Self.groups }
        return Self.groups.compactMap { group in
            let items = group.items.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.keys.localizedCaseInsensitiveContains(text) }
            return items.isEmpty ? nil : Group(title: group.title, icon: group.icon, items: items)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(store.theme.accent.opacity(0.18)))
                    .foregroundStyle(store.theme.accent)
                Text("Keyboard Shortcuts")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("", text: $query)
                        .placeholder("Search", isShown: query.isEmpty)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .onKeyPress(.escape) { store.toggleShortcuts(); return .handled }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(width: 200, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.07)))
                Button { store.toggleShortcuts() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.primary.opacity(0.07)))
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .frame(height: 62)

            Divider().opacity(0.6)

            ScrollView {
                if filtered.isEmpty {
                    Text("No shortcuts for “\(query)”")
                        .foregroundStyle(.secondary)
                        .padding(40)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 18, alignment: .top), GridItem(.flexible(), alignment: .top)],
                              alignment: .leading, spacing: 18) {
                        ForEach(filtered) { group in
                            GroupCard(group: group)
                        }
                    }
                    .padding(20)
                }
            }
            .scrollIndicators(.never)
        }
        .frame(width: 720)
        .frame(maxHeight: 600)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(store.colorScheme == .dark ? Color(white: 0.13).opacity(0.85) : Color.white.opacity(0.9))
        )
        .glassBackground(cornerRadius: 24)
        .shadow(color: .black.opacity(0.25), radius: 40, y: 18)
        .padding(.vertical, 44)
        .foregroundStyle(.primary)
        .environment(\.colorScheme, store.colorScheme)
        .animation(.snappy(duration: 0.2), value: query)
        .onAppear { Task { @MainActor in isFocused = true } }
    }
}

private struct GroupCard: View {
    let group: ShortcutsSheet.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(group.title, systemImage: group.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
            ForEach(group.items) { item in
                HStack {
                    Text(item.title)
                        .font(.system(size: 12.5))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    KeyCaps(keys: item.keys)
                }
                .frame(height: 26)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.045)))
    }
}

/// "⇧⌘T" → tuş başlıkları; boşlukla ayrılan alternatifler ayrı gösterilir.
private struct KeyCaps: View {
    let keys: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(keys.split(separator: " ").enumerated()), id: \.offset) { _, combo in
                HStack(spacing: 2) {
                    ForEach(Array(Self.split(String(combo)).enumerated()), id: \.offset) { _, key in
                        Text(key)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .frame(minWidth: 18)
                            .padding(.horizontal, 3)
                            .frame(height: 19)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(.primary.opacity(0.08))
                                    .shadow(color: .black.opacity(0.12), radius: 0, y: 1)
                            )
                    }
                }
            }
        }
    }

    /// Değiştirici tuşlar tek tek, geri kalan ("1…9", "Tab") tek parça.
    static func split(_ combo: String) -> [String] {
        let modifiers: Set<Character> = ["⌘", "⇧", "⌥", "⌃"]
        var result: [String] = []
        var rest = ""
        for char in combo {
            if modifiers.contains(char), rest.isEmpty { result.append(String(char)) } else { rest.append(char) }
        }
        if !rest.isEmpty { result.append(rest) }
        return result
    }
}
