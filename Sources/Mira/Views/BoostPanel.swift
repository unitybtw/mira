import SwiftUI

/// Arc'taki Boost düzenleyicisi: sayfanın sağ üstünde yüzen kart. Renk, yazı tipi, öğe gizleme ve kendi CSS'in.
/// Yapılan her değişiklik sayfaya anında yansır ve bu site için hatırlanır.
struct BoostPanel: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var styles = SiteStyles.shared
    @ViewState private var showsCode = false
    @ViewState private var appeared = false

    private var host: String { tab.displayURL?.host() ?? "" }
    private var displayHost: String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }

    private var boost: Binding<SiteStyles.Boost> {
        Binding(get: { styles.boost(for: host) }, set: { styles.setBoost($0, for: host) })
    }

    var body: some View {
        let current = boost.wrappedValue
        VStack(alignment: .leading, spacing: 0) {
            header(current)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)

            VStack(alignment: .leading, spacing: 16) {
                colorSection(current)
                fontSection(current)
                zapSection
                codeSection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .opacity(current.isEnabled ? 1 : 0.4)
            .allowsHitTesting(current.isEnabled)
            .animation(.easeOut(duration: 0.2), value: current.isEnabled)
        }
        .frame(width: 304)
        // Açık renkli sayfaların üstünde de okunaklı kalsın: camın altında yarı saydam bir zemin.
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(store.colorScheme == .dark ? Color(white: 0.13).opacity(0.82) : Color.white.opacity(0.86))
        )
        .glassBackground(cornerRadius: 22)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    AngularGradient(colors: rainbow.map { $0.opacity(current.isActive && current.isEnabled ? 0.55 : 0) }, center: .center),
                    lineWidth: 1.2
                )
                .animation(.easeOut(duration: 0.4), value: current.isActive && current.isEnabled)
        )
        .shadow(color: .black.opacity(0.22), radius: 26, y: 12)
        .environment(\.colorScheme, store.colorScheme)
        .scaleEffect(appeared ? 1 : 0.92, anchor: .topTrailing)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { appeared = true } }
    }

    private var rainbow: [Color] { [.pink, .orange, .yellow, .green, .teal, .blue, .purple, .pink] }

    // MARK: Başlık

    private func header(_ current: SiteStyles.Boost) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(AngularGradient(colors: rainbow, center: .center))
                    .opacity(current.isActive && current.isEnabled ? 1 : 0.25)
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Boost")
                    .font(.system(size: 14, weight: .semibold))
                Text(displayHost)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: boost.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tooltip(current.isEnabled ? "Turn Boost off for now" : "Turn Boost on")
            Button { store.closeBoost() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.primary.opacity(0.07)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .tooltip("Close (Esc)")
            .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: Renk

    private static let presets: [Double] = [0, 28, 48, 140, 190, 220, 265, 320]

    private func colorSection(_ current: SiteStyles.Boost) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle("Color") {
                if current.hasColor {
                    Button("Remove color") { withAnimation(.snappy) { boost.wrappedValue.tint = 0 } }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            }
            ColorPad(hue: current.hue, tint: current.tint) { newHue, newTint in
                var next = boost.wrappedValue
                next.hue = newHue
                next.tint = newTint
                boost.wrappedValue = next
            }
            .frame(height: 118)
            HStack(spacing: 0) {
                ForEach(Self.presets, id: \.self) { hue in
                    let isOn = current.hasColor && abs(current.hue - hue) < 4
                    Button {
                        withAnimation(.snappy) {
                            var next = boost.wrappedValue
                            next.hue = hue
                            if !next.hasColor { next.tint = 0.55 }
                            boost.wrappedValue = next
                        }
                    } label: {
                        Circle()
                            .fill(Color(hue: hue / 360, saturation: 0.8, brightness: 0.95))
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: isOn ? 2 : 0))
                            .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                            .scaleEffect(isOn ? 1.15 : 1)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Dark mode")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(get: { styles.isDark(for: host) }, set: { styles.setDark($0, for: host) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .padding(.top, 2)
        }
    }

    // MARK: Yazı tipi

    private func fontSection(_ current: SiteStyles.Boost) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle("Font") { EmptyView() }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SiteStyles.fonts, id: \.key) { font in
                        FontCard(name: font.name, family: font.key.isEmpty ? nil : font.name,
                                 design: design(for: font.key), isSelected: current.font == font.key) {
                            withAnimation(.snappy(duration: 0.2)) { boost.wrappedValue.font = font.key }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
        }
    }

    private func design(for key: String) -> Font.Design? {
        switch key {
        case "system": .default
        case "serif": .serif
        case "rounded": .rounded
        case "mono": .monospaced
        default: nil
        }
    }

    // MARK: Öğe gizleme

    private var zapSection: some View {
        let count = styles.zappedCount(for: host)
        return HStack(spacing: 10) {
            Button { store.startZapping(tab) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "cursorarrow.rays")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Hide Elements")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(
                    Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.32, blue: 0.3), Color(red: 0.95, green: 0.2, blue: 0.45)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .tooltip("Click the element you want to hide (⌥⌘X)")
            VStack(alignment: .leading, spacing: 0) {
                Text(count == 0 ? "Remove ads and boxes" : "\(count) elements hidden")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                if count > 0 {
                    Button("Restore") { withAnimation(.snappy) { styles.clearZaps(for: host) } }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.snappy, value: count)
    }

    // MARK: Kod

    private var codeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { showsCode.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(showsCode ? 90 : 0))
                    Image(systemName: "curlybraces")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Your CSS")
                        .font(.system(size: 12, weight: .medium))
                    if !boost.wrappedValue.css.isEmpty {
                        Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                    }
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if boost.wrappedValue.isActive {
                Button("Reset") { withAnimation(.snappy) { boost.wrappedValue = SiteStyles.Boost() } }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .transition(.opacity)
            }
            }

            if showsCode {
                ZStack(alignment: .topLeading) {
                    if boost.wrappedValue.css.isEmpty {
                        Text(".sidebar { display: none }")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: boost.css)
                        .font(.system(size: 11, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                }
                .frame(height: 96)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.06)))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

private struct SectionTitle<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title.uppercased(with: Locale(identifier: "en")))
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(.secondary)
            Spacer()
            trailing
        }
    }
}

/// Arc'taki renk plakası: yatayda ton, dikeyde yoğunluk. Tutamağı sürükleyerek seçilir.
private struct ColorPad: View {
    let hue: Double
    let tint: Double
    let onChange: (Double, Double) -> Void
    @ViewState private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let point = CGPoint(x: CGFloat(hue / 360) * size.width, y: (1 - CGFloat(tint)) * size.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 0.85, brightness: 0.97) },
                                         startPoint: .leading, endPoint: .trailing))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [.clear, Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.primary.opacity(0.1), lineWidth: 0.5)
                if tint > 0.01 {
                    Circle()
                        .fill(Color(hue: hue / 360, saturation: 0.85 * tint + 0.1, brightness: 0.97))
                        .frame(width: isDragging ? 30 : 24, height: isDragging ? 30 : 24)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                        .position(x: min(max(point.x, 12), size.width - 12), y: min(max(point.y, 12), size.height - 12))
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("Click to pick a color")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.black.opacity(0.55))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.7)))
                        .position(x: size.width / 2, y: size.height - 22)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { withAnimation(.snappy(duration: 0.15)) { isDragging = true } }
                        let nextHue = (min(max(drag.location.x / max(size.width, 1), 0), 1) * 360).rounded()
                        let nextTint = max(0.08, min(1, 1 - drag.location.y / max(size.height, 1)))
                        onChange(nextHue, nextTint)
                    }
                    .onEnded { _ in withAnimation(.snappy(duration: 0.2)) { isDragging = false } }
            )
        }
        .animation(.snappy(duration: 0.2), value: tint > 0.01)
    }
}

private struct FontCard: View {
    let name: String
    let family: String?
    let design: Font.Design?
    let isSelected: Bool
    let action: () -> Void
    @ViewState private var isHovering = false

    private var sample: Font {
        if let design { return .system(size: 19, weight: .medium, design: design) }
        if let family { return .custom(family == "Typewriter" ? "American Typewriter" : family, size: 19) }
        return .system(size: 19, weight: .medium)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text("Aa")
                    .font(sample)
                    .frame(height: 24)
                Text(name)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 62, height: 56)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : .primary.opacity(isHovering ? 0.08 : 0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovering = $0 }
    }
}
