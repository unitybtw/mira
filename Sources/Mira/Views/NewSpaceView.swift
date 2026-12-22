import SwiftUI

/// Arc'taki "Create Space" ekranı: ad, simge, renk ve profil. Seçilen renk pencerede canlı önizlenir.
struct NewSpaceView: View {
    @EnvironmentObject private var store: BrowserStore
    @FocusState private var nameFocused: Bool
    @ViewState private var showsIcons = false

    var body: some View {
        let theme = store.theme
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("New Space")
                    .font(.system(size: 20, weight: .semibold))
                Spacer()
                IconButton(systemName: "xmark", help: "Cancel (Esc)") { store.cancelNewSpace() }
            }
            Text("Keep work, school or hobbies apart, each with its own tabs and color.")
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryForeground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            nameField
                .padding(.top, 18)

            if showsIcons {
                IconPicker(selected: draftBinding.icon) { withAnimation(IconPicker.animation) { showsIcons = false } }
                    .padding(.top, 8)
                    .transition(IconPicker.transition)
            }

            SectionTitle("Color").padding(.top, 20)
            ThemeSwatches(themeID: draftBinding.themeID)
                .padding(.top, 8)

            SectionTitle("Profile").padding(.top, 20)
            ProfileChoice(ownProfile: draftBinding.ownProfile)
                .padding(.top, 8)

            Spacer(minLength: 16)

            GlassActionButton(title: "Create Space", prominent: true, tint: theme.accent, fullWidth: true) {
                store.createSpaceFromDraft()
            }
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { nameFocused = true }
        .onExitCommand { store.cancelNewSpace() }
        .animation(.easeInOut(duration: 0.35), value: theme.id)
    }

    private var nameField: some View {
        let theme = store.theme
        return HStack(spacing: 8) {
            Button {
                withAnimation(IconPicker.animation) { showsIcons.toggle() }
            } label: {
                SpaceIcon(icon: store.spaceDraft?.icon ?? "sparkles", size: 14)
                    .frame(width: 30, height: 30)
                    .background(theme.selectedFill.opacity(showsIcons ? 1 : 0.55),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .tooltip("Choose icon")

            TextField("", text: draftBinding.name)
                .placeholder("Space name", isShown: store.spaceDraft?.name.isEmpty ?? false)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .focused($nameFocused)
                .onSubmit { store.createSpaceFromDraft() }
        }
        .padding(.horizontal, 5)
        .frame(height: 40)
        .background(theme.fieldFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(theme.foreground.opacity(nameFocused ? 0.25 : 0), lineWidth: 1)
        )
    }

    private var draftBinding: Binding<SpaceDraft> {
        Binding(
            get: { store.spaceDraft ?? SpaceDraft(icon: "sparkles", themeID: SpaceTheme.all[0].id) },
            // Ekran kapanırken isim alanı son değerini yazar; taslak bittiyse yeniden açılmasın.
            set: { if store.spaceDraft != nil { store.spaceDraft = $0 } }
        )
    }
}

private struct SectionTitle: View {
    let text: String
    @EnvironmentObject private var store: BrowserStore

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(store.theme.secondaryForeground)
    }
}

/// Simge ızgarası; seçince kapanır.
/// Alan simgesi: SF Symbol ya da emoji; değişince yumuşakça yer değiştirir.
struct SpaceIcon: View {
    let icon: String
    var size: CGFloat = 13

    var body: some View {
        Group {
            if Space.isEmoji(icon) {
                Text(icon).font(.system(size: size * 1.1))
            } else {
                Image(systemName: icon).font(.system(size: size, weight: .medium))
            }
        }
        .id(icon)
        .transition(.scale(scale: 0.5).combined(with: .opacity))
        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: icon)
    }
}

/// Kenar çubuğundaki alan başlığının simgesi: tıklayınca simge/emoji seçici açılır.
struct SpaceIconButton: View {
    let space: Space
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var showsPicker = false
    @ViewState private var isHovered = false

    var body: some View {
        Button { showsPicker.toggle() } label: {
            SpaceIcon(icon: space.icon, size: 11)
                .frame(width: 18, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered || showsPicker ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Choose an icon or emoji")
        // Sağa açılır: simge pencerenin sol kenarına yakın, alta açılınca pencerenin dışına taşıyordu.
        .popover(isPresented: $showsPicker, arrowEdge: .trailing) {
            IconPicker(selected: Binding(
                get: { space.icon },
                set: { store.setIcon($0, for: space.id) }
            )) { showsPicker = false }
            .frame(width: 252)
            .padding(8)
            .environmentObject(store)
        }
    }
}

/// Simge ve emoji seçici: üstte "Simge / Emoji" sekmeleri, altta aynı boyutta ızgara.
/// İki ızgara da 6×6 olduğu için sekme değişince yükseklik zıplamaz.
struct IconPicker: View {
    @Binding var selected: String
    let onPick: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var showsEmoji: Bool?
    @Namespace private var pill
    @Namespace private var mark

    static let animation = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let transition = AnyTransition.asymmetric(
        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .offset(y: -4)),
        removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
    )

    private var isEmojiTab: Bool { showsEmoji ?? Space.isEmoji(selected) }

    var body: some View {
        let theme = store.theme
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                tab("Icon", emoji: false)
                tab("Emoji", emoji: true)
            }
            .padding(2)
            .background(theme.fieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            ZStack {
                if isEmojiTab {
                    grid(Space.emojis).transition(.opacity.combined(with: .offset(x: 10)))
                } else {
                    grid(Space.icons).transition(.opacity.combined(with: .offset(x: -10)))
                }
            }
        }
        .padding(6)
        .background(theme.tileFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tab(_ title: String, emoji: Bool) -> some View {
        let theme = store.theme
        let isOn = isEmojiTab == emoji
        return Button {
            withAnimation(Self.animation) { showsEmoji = emoji }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isOn ? theme.foreground : theme.secondaryForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.selectedFill)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func grid(_ items: [String]) -> some View {
        let theme = store.theme
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4) {
            ForEach(items, id: \.self) { icon in
                Button {
                    withAnimation(Self.animation) { selected = icon }
                    // Seçim halkası yerine oturduktan sonra kapanır.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { onPick() }
                } label: {
                    SpaceIcon(icon: icon, size: 13)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if icon == selected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(theme.selectedFill)
                                    .matchedGeometryEffect(id: "mark", in: mark)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

/// Hazır renkler ve kendi rengin; seçim tüm pencereye anında yansır.
private struct ThemeSwatches: View {
    @Binding var themeID: String
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var showsPicker = false

    var body: some View {
        VStack(spacing: 10) {
            swatches
            if showsPicker {
                // Başlangıç rengi seçili temanın kendi rengi (pencerede görünen açık/koyu tonu değil).
                CustomColorPicker(themeID: $themeID, initial: SpaceTheme.baseColor(of: themeID) ?? SpaceTheme.named(themeID).accent)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }

    private var swatches: some View {
        let theme = store.theme
        let isCustom = SpaceTheme.baseColor(of: themeID) != nil
        // Örnekler pencerede gerçekten görünecek tonla çizilir; seçilen renk ile pencere aynı görünür.
        let scheme: ColorScheme = colorScheme
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 10) {
            ForEach(SpaceTheme.all) { option in
                Button {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        themeID = option.id
                        showsPicker = false
                    }
                } label: {
                    Swatch(fill: AnyShapeStyle(option.adapted(to: scheme).gradient), isSelected: option.id == themeID, ring: theme.foreground)
                }
                .buttonStyle(PressableStyle())
                .tooltip(option.name)
            }
            Button {
                withAnimation(BrowserStore.spring) { showsPicker.toggle() }
            } label: {
                Swatch(
                    fill: isCustom
                        ? AnyShapeStyle(SpaceTheme.named(themeID).adapted(to: scheme).gradient)
                        : AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)),
                    isSelected: isCustom,
                    ring: theme.foreground
                )
            }
            .buttonStyle(PressableStyle())
            .tooltip("Custom color")
        }
    }
}

private struct Swatch: View {
    let fill: AnyShapeStyle
    let isSelected: Bool
    let ring: Color

    var body: some View {
        Circle()
            .fill(fill)
            .frame(width: 24, height: 24)
            .overlay(Circle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
            .padding(3)
            .overlay(Circle().strokeBorder(ring.opacity(isSelected ? 0.9 : 0), lineWidth: 2))
            .frame(maxWidth: .infinity)
            .contentShape(Circle())
    }
}

/// Ortak ya da ayrı profil (çerezler, girişler).
private struct ProfileChoice: View {
    @Binding var ownProfile: Bool
    @EnvironmentObject private var store: BrowserStore
    @Namespace private var pill

    var body: some View {
        let theme = store.theme
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                option("Shared", icon: "person.2", value: false)
                option("Separate", icon: "person.crop.circle", value: true)
            }
            .padding(3)
            .background(theme.fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(ownProfile
                 ? "This space's cookies and sign-ins are kept completely apart from other spaces."
                 : "Uses the same sign-ins and cookies as other spaces.")
                .font(.system(size: 11))
                .foregroundStyle(theme.secondaryForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(_ title: String, icon: String, value: Bool) -> some View {
        let theme = store.theme
        return Button {
            withAnimation(BrowserStore.snappy) { ownProfile = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .medium))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background {
                if ownProfile == value {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.selectedFill)
                        .matchedGeometryEffect(id: "profile", in: pill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Kenar çubuğunun altındaki "+": Arc'taki gibi yeni sekme, klasör ya da alan.
struct NewItemMenu: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var panels = WebPanels.shared
    @ViewState private var isHovered = false

    var body: some View {
        Menu {
            Button("New Tab") { store.showPalette(editCurrentTab: false) }
            Button("New Folder") { store.createFolder() }
            Divider()
            Button("New Space…") { store.addSpace() }
            Divider()
            // Panel düğmesi alt çubuğu kalabalıklaştırıyordu; buraya ve ⌥⌘P'ye taşındı.
            Button(panels.isVisible ? "Hide Notes and Web Panels" : "Notes and Web Panels") { panels.toggle() }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(store.theme.foreground.opacity(0.78))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("New…")
    }
}


/// Uygulamanın içinde açılan renk seçici: doygunluk/parlaklık alanı ve renk tonu şeridi.
/// macOS'un ayrı renk penceresi yerine Arc'taki gibi doğrudan alan ekranında durur.
private struct CustomColorPicker: View {
    @Binding var themeID: String
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var hue: Double
    @ViewState private var saturation: Double
    @ViewState private var brightness: Double

    init(themeID: Binding<String>, initial: Color) {
        _themeID = themeID
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (NSColor(initial).usingColorSpace(.sRGB) ?? .systemPurple).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        _hue = ViewState(wrappedValue: Double(h))
        _saturation = ViewState(wrappedValue: max(0.25, Double(s)))
        _brightness = ViewState(wrappedValue: max(0.45, Double(b)))
    }

    private var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
    private var pureHue: Color { Color(hue: hue, saturation: 1, brightness: 1) }

    var body: some View {
        let theme = store.theme
        VStack(spacing: 10) {
            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [.white, pureHue], startPoint: .leading, endPoint: .trailing))
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                    Knob(color: color)
                        .position(x: saturation * size.width, y: (1 - brightness) * size.height)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    saturation = min(1, max(0, value.location.x / size.width))
                    brightness = min(1, max(0.15, 1 - value.location.y / size.height))
                    apply()
                })
            }
            .frame(height: 110)

            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(
                            colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) },
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(height: 12)
                    Knob(color: pureHue)
                        .position(x: hue * width, y: 6)
                }
                .frame(height: 12)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    hue = min(0.999, max(0, value.location.x / width))
                    apply()
                })
            }
            .frame(height: 16)
            .padding(.horizontal, 6)
        }
        .padding(10)
        .background(theme.fieldFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func apply() {
        themeID = SpaceTheme.customID(for: color)
    }
}

private struct Knob: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .allowsHitTesting(false)
    }
}
