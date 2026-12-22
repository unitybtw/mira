import SwiftUI

/// ⌃Tab: son kullanılan sekmeler cam bir panelde; ⌃ bırakılınca seçilen sekmeye geçilir.
struct TabSwitcher: View {
    @EnvironmentObject private var store: BrowserStore
    @Namespace private var highlight

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(Array(store.switcherTabs.enumerated()), id: \.element.id) { index, tab in
                        SwitcherTile(tab: tab, isSelected: index == store.switcherIndex, highlight: highlight)
                            .id(index)
                            .onTapGesture { store.commitSwitcher(at: index) }
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.never)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: store.switcherIndex) {
                withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(store.switcherIndex, anchor: .center) }
            }
        }
        .glassBackground(cornerRadius: 24)
        .shadow(color: .black.opacity(0.22), radius: 30, y: 12)
        .padding(40)
    }
}

private struct SwitcherTile: View {
    @ObservedObject var tab: BrowserTab
    let isSelected: Bool
    let highlight: Namespace.ID

    var body: some View {
        VStack(spacing: 8) {
            FaviconView(tab: tab, size: 26)
                .frame(width: 52, height: 52)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .scaleEffect(isSelected ? 1.06 : 1)
            Text(tab.title.isEmpty ? "New Tab" : tab.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 30, alignment: .top)
            Text(tab.displayURL?.host()?.replacingOccurrences(of: "www.", with: "") ?? "")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .frame(width: 112)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.primary.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.primary.opacity(0.14), lineWidth: 1)
                    )
                    .matchedGeometryEffect(id: "highlight", in: highlight)
            }
        }
        .contentShape(Rectangle())
    }
}
