import SwiftUI

/// Zen ve Edge'deki sekme önizlemesi: sayfanın son görüntüsü, başlığı ve durumu.
struct TabPreviewCard: View {
    static let height: CGFloat = 214
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore

    private var host: String {
        let host = tab.displayURL?.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                if let image = tab.thumbnail {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 264, height: 142, alignment: .top)
                        .clipped()
                        .transition(.opacity)
                } else {
                    LinearGradient(colors: [store.theme.accent.opacity(0.28), store.theme.accent.opacity(0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    FaviconView(tab: tab, size: 30)
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if tab.isSleeping {
                    Color.black.opacity(0.25)
                    Label("Sleeping", systemImage: "moon.zzz.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Capsule().fill(.black.opacity(0.45)))
                }
            }
            .frame(width: 264, height: 142)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            .animation(.easeOut(duration: 0.2), value: tab.thumbnail == nil)

            VStack(alignment: .leading, spacing: 4) {
                Text(tab.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    FaviconView(tab: tab, size: 12)
                    Text(host.isEmpty ? "New tab" : host)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if tab.media?.isAudible == true {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(store.theme.accent)
                    }
                    if tab.isCapturing {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                    }
                    Text(Self.relative(tab.lastActive))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 3)
        }
        .padding(8)
        .frame(width: 280, height: Self.height, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(store.colorScheme == .dark ? Color(white: 0.15).opacity(0.9) : Color.white.opacity(0.92))
        )
        .glassBackground(cornerRadius: 17)
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
        .foregroundStyle(store.theme.foreground)
        .environment(\.colorScheme, store.colorScheme)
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
