import SwiftUI

/// İlk açılışta tüm pencereyi kaplayan karşılama ve kurulum akışı.
/// Tarayıcının gerçek SpaceTheme renkleri, GrainOverlay dokusu, açık/koyu görünümü ve
/// Liquid Glass malzemesiyle tamamen uyumlu çalışır; sağdaki Mira önizlemesi her seçimi canlı yansıtır.
struct OnboardingView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var preferences = Preferences.shared
    @Environment(\.colorScheme) private var colorScheme

    @ViewState private var step: Step = .welcome
    @ViewState private var forward = true
    @ViewState private var spaceName = ""
    @ViewState private var spaceIcon = "sparkles"
    @ViewState private var themeID = SpaceTheme.all[0].id
    @ViewState private var imported: [String: Int] = [:]
    @ViewState private var arcImport: BrowserStore.ArcImportSummary?
    @ViewState private var isDefault = Preferences.shared.isDefaultBrowser
    @ViewState private var triedPalette = false
    @ViewState private var closing = false

    enum Step: Int, CaseIterable {
        case welcome, personalize, privacy, importWorld, ready

        var shortTitle: String {
            switch self {
            case .welcome: "Welcome"
            case .personalize: "Space & Look"
            case .privacy: "Search & Privacy"
            case .importWorld: "Bring Your World"
            case .ready: "Command Bar"
            }
        }
    }

    private var effectiveScheme: ColorScheme {
        switch preferences.appearance {
        case .light: .light
        case .dark: .dark
        case .system: colorScheme
        }
    }

    private var liveTheme: SpaceTheme {
        SpaceTheme.named(themeID).adapted(to: effectiveScheme)
    }

    var body: some View {
        let theme = liveTheme
        ZStack {
            OnboardingBackdrop(theme: theme)
                .background(WindowDragArea())

            Group {
                if step == .welcome {
                    WelcomeStage(
                        theme: theme,
                        onStart: { go(.personalize) },
                        onSkip: { finish() }
                    )
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .opacity.combined(with: .scale(scale: 1.03))
                    ))
                } else {
                    setupStage(theme: theme)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
        }
        .foregroundStyle(theme.foreground)
        .scaleEffect(closing ? 1.035 : 1)
        .opacity(closing ? 0 : 1)
        .onAppear {
            store.hidePalette()
            spaceName = store.currentSpace.name
            spaceIcon = store.currentSpace.icon
            themeID = store.currentSpace.themeID
        }
        // ⌘T adımı: kullanıcı kısayola gerçekten basınca komut çubuğu yakalanıp canlı önizlemede gösterilir.
        .onChange(of: store.isPaletteVisible) {
            guard store.isPaletteVisible else { return }
            store.hidePalette()
            if step == .ready {
                withAnimation(BrowserStore.spring) { triedPalette = true }
            }
        }
    }

    // MARK: - Kurulum Sahnesi

    private func setupStage(theme: SpaceTheme) -> some View {
        VStack(spacing: 0) {
            // Üst durum çubuğu: adım adı + hızlı atla
            HStack {
                HStack(spacing: 8) {
                    MiraPlanetMark(isLight: theme.isLight, accent: theme.accent, progress: 1, animateOrbit: false)
                        .frame(width: 22, height: 22)
                    Text("Mira Setup")
                        .font(.system(size: 13, weight: .semibold))
                        .opacity(0.85)
                }
                Spacer()
                Button("Skip Setup") { finish() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.secondaryForeground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Capsule())
            }
            .padding(.top, max(16, store.titlebar.centerY - 12))
            .padding(.leading, max(28, store.titlebar.trailing + 18))
            .padding(.trailing, 28)

            Spacer(minLength: 20)

            // İki sütunlu ana alan: 800pt minimum pencere genişliğinde bile taşmayacak esnek yerleşim
            HStack(alignment: .center, spacing: 32) {
                ZStack(alignment: .topLeading) {
                    // Küçük pencerede ya da çok tarayıcı listelenince adım sığmazsa kaydırılır.
                    ViewThatFits(in: .vertical) {
                        stepContent(theme: theme)
                        ScrollView { stepContent(theme: theme) }.scrollIndicators(.never)
                    }
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .offset(x: forward ? 34 : -34).combined(with: .opacity),
                            removal: .offset(x: forward ? -34 : 34).combined(with: .opacity)
                        ))
                }
                .frame(minWidth: 320, idealWidth: 390, maxWidth: 410, minHeight: 370, alignment: .topLeading)

                LiveMiraPreview(
                    theme: theme,
                    spaceName: spaceName,
                    spaceIcon: spaceIcon,
                    sidebarStyle: preferences.sidebarStyle,
                    searchEngine: preferences.searchEngine,
                    blockerOn: store.isBlockerEnabled,
                    step: step,
                    bookmarkCount: imported.values.reduce(0, +),
                    isDefault: isDefault,
                    triedPalette: triedPalette
                )
                .frame(minWidth: 340, idealWidth: 460, maxWidth: 480, minHeight: 320, maxHeight: 340)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 20)

            footer(theme: theme)
                .padding(.horizontal, 40)
                .padding(.bottom, 30)
        }
    }

    // MARK: - Adımlar

    @ViewBuilder
    private func stepContent(theme: SpaceTheme) -> some View {
        switch step {
        case .welcome:
            EmptyView()

        case .personalize:
            VStack(alignment: .leading, spacing: 22) {
                StepHeader(
                    title: "Make it yours",
                    detail: "Pick an appearance, customize your first Space, and watch Mira adapt in real time.",
                    theme: theme
                )

                // Görünüm (System / Light / Dark)
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Appearance", theme: theme)
                    AppearanceSegment(appearance: $preferences.appearance, theme: theme)
                }

                // Kenar çubuğu stili (yalnızca macOS 26+ Liquid Glass destekli cihazlarda)
                if Theme.usesGlass {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Sidebar Style", theme: theme)
                        SidebarStyleSegment(style: $preferences.sidebarStyle, theme: theme)
                    }
                }

                // İlk Space adı, simgesi ve rengi
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("First Space", theme: theme)
                    HStack(spacing: 10) {
                        SpaceIconPicker(selected: $spaceIcon, theme: theme)
                        TextField("", text: $spaceName)
                            .placeholder("Space name", isShown: spaceName.isEmpty)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(theme.foreground)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fieldFill))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.foreground.opacity(0.12), lineWidth: 0.7))
                            .onSubmit { next() }
                    }
                    ThemeSwatchRow(themeID: $themeID, scheme: effectiveScheme, fg: theme.foreground)
                        .padding(.top, 2)
                }
            }

        case .privacy:
            VStack(alignment: .leading, spacing: 22) {
                StepHeader(
                    title: "Search & privacy",
                    detail: "Choose your default search engine. Mira can also block ads and trackers.",
                    theme: theme
                )

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Search Engine", theme: theme)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(SearchEngine.allCases) { engine in
                            let selected = preferences.searchEngine == engine
                            Button {
                                withAnimation(BrowserStore.snappy) { preferences.searchEngine = engine }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "magnifyingglass")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(selected ? theme.accent : theme.secondaryForeground)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text(engine.name)
                                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? theme.selectedFill : theme.tileFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(theme.foreground.opacity(selected ? 0.24 : 0.08), lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(PressableStyle(scale: 0.97))
                        }
                    }
                }

                // Yerleşik reklam ve izleyici engelleyici kartı
                Button {
                    withAnimation(BrowserStore.snappy) { store.toggleBlocker() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.isBlockerEnabled ? "shield.lefthalf.filled.badge.checkmark" : "shield.slash")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(store.isBlockerEnabled ? theme.accent : theme.secondaryForeground)
                            .frame(width: 28)
                            .contentTransition(.symbolEffect(.replace))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Built-in Ad & Tracker Blocker")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(store.isBlockerEnabled ? "On for every site" : "Off. You can turn it on later in Settings.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryForeground)
                        }
                        Spacer()
                        Toggle("", isOn: .constant(store.isBlockerEnabled))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .allowsHitTesting(false)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.tileFill))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.foreground.opacity(0.1), lineWidth: 0.7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

        case .importWorld:
            VStack(alignment: .leading, spacing: 20) {
                StepHeader(
                    title: "Bring your world",
                    detail: "Import bookmarks directly on your Mac and optionally set Mira as your default browser.",
                    theme: theme
                )

                if ArcImport.isAvailable {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Moving from Arc", theme: theme)
                        SetupActionRow(
                            icon: arcImport == nil ? "square.stack.3d.up" : "checkmark.circle.fill",
                            title: "Spaces and pinned tabs",
                            subtitle: arcImport.map { $0.isEmpty ? "Everything is already here" : "Added \($0.text)" }
                                ?? "Folders, favorites and colors come along",
                            done: arcImport != nil,
                            theme: theme
                        ) {
                            Task {
                                guard let summary = await store.importFromArc() else { return }
                                withAnimation(BrowserStore.spring) { arcImport = summary }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Bookmarks", theme: theme)
                    ForEach(BookmarkStore.chromiumSources.prefix(3), id: \.name) { source in
                        SetupActionRow(
                            icon: imported[source.name] == nil ? "square.and.arrow.down" : "checkmark.circle.fill",
                            title: source.name,
                            subtitle: importSubtitle(for: imported[source.name], fallback: "Import directly from this Mac"),
                            done: imported[source.name] != nil,
                            theme: theme
                        ) {
                            let count = BookmarkStore.shared.importChromium(from: source.url, source: source.name)
                            withAnimation(BrowserStore.spring) { imported[source.name] = count }
                        }
                    }
                    SetupActionRow(
                        icon: imported["file"] == nil ? "doc.badge.plus" : "checkmark.circle.fill",
                        title: "Safari or HTML file",
                        subtitle: importSubtitle(for: imported["file"], fallback: "Choose an exported .html bookmarks file"),
                        done: imported["file"] != nil,
                        theme: theme
                    ) {
                        if let count = store.importBookmarksFromFile() {
                            withAnimation(BrowserStore.spring) {
                                imported["file"] = count
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Default Browser", theme: theme)
                    SetupActionRow(
                        icon: isDefault ? "checkmark.seal.fill" : "safari",
                        title: isDefault ? "Mira is your default browser" : "Make Mira the default browser",
                        subtitle: isDefault ? "Links from Mail and Messages will open here" : "Open external links directly in Mira",
                        done: isDefault,
                        theme: theme
                    ) {
                        Task {
                            await Preferences.shared.makeDefaultBrowser()
                            withAnimation(BrowserStore.spring) { isDefault = Preferences.shared.isDefaultBrowser }
                        }
                    }
                }
            }

        case .ready:
            VStack(alignment: .leading, spacing: 22) {
                StepHeader(
                    title: "Everything starts with ⌘T",
                    detail: "Search the web, switch tabs, calculate math, convert units, or run any command in one keystroke. Press ⌘T now — or click the keys below.",
                    theme: theme
                )

                HStack(spacing: 10) {
                    Button {
                        withAnimation(BrowserStore.spring) { triedPalette.toggle() }
                    } label: {
                        HStack(spacing: 8) {
                            SetupKeyCap(label: "⌘", lit: triedPalette, theme: theme)
                            SetupKeyCap(label: "T", lit: triedPalette, theme: theme)
                        }
                    }
                    .buttonStyle(.plain)

                    if triedPalette {
                        Label("Nice — you're ready", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.foreground)
                            .padding(.leading, 8)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }

                // Hızlı kısayol özeti
                VStack(spacing: 6) {
                    ShortcutHintRow(keys: "⌘S", label: "Toggle vertical sidebar", theme: theme)
                    ShortcutHintRow(keys: "⌃⇧=", label: "Open Split View side by side", theme: theme)
                    ShortcutHintRow(keys: "⌘E", label: "Ask Mira about a page", theme: theme)
                }
                .padding(.top, 4)
            }
        }
    }

    private func importSubtitle(for count: Int?, fallback: String) -> String {
        guard let count else { return fallback }
        return count == 0 ? "No new bookmarks found" : "\(count) bookmarks imported"
    }

    // MARK: - Alt Gezinme Çubuğu

    private func footer(theme: SpaceTheme) -> some View {
        let steps = Array(Step.allCases.dropFirst())
        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(steps, id: \.rawValue) { item in
                    let isCurrent = item == step
                    let isPast = item.rawValue < step.rawValue
                    Button {
                        go(item)
                    } label: {
                        Capsule()
                            .fill(theme.foreground.opacity(isCurrent ? 0.92 : isPast ? 0.45 : 0.18))
                            .frame(width: isCurrent ? 24 : 7, height: 7)
                    }
                    .buttonStyle(.plain)
                    .tooltip(item.shortTitle)
                }
            }
            .animation(BrowserStore.spring, value: step)

            Spacer()

            if step.rawValue > Step.personalize.rawValue {
                SetupButton(title: "Back", theme: theme) {
                    if let previous = Step(rawValue: step.rawValue - 1) { go(previous) }
                }
            }

            SetupButton(title: continueTitle, prominent: true, theme: theme) {
                next()
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private var continueTitle: String {
        switch step {
        case .importWorld where imported.isEmpty && arcImport == nil && !isDefault: "Skip for Now"
        case .ready: "Start Browsing"
        default: "Continue"
        }
    }

    // MARK: - Akış Kontrolü

    private func next() {
        switch step {
        case .personalize:
            applySpaceChanges()
            go(.privacy)
        case .ready:
            finish()
        default:
            if let following = Step(rawValue: step.rawValue + 1) { go(following) }
        }
    }

    private func applySpaceChanges() {
        let trimmed = spaceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { store.renameSpace(store.currentSpaceID, to: trimmed) }
        store.setSpaceIcon(spaceIcon, for: store.currentSpaceID)
        store.setTheme(themeID, for: store.currentSpaceID)
    }

    private func go(_ target: Step) {
        if step == .personalize { applySpaceChanges() }
        forward = target.rawValue >= step.rawValue
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { step = target }
    }

    private func finish() {
        applySpaceChanges()
        withAnimation(.easeIn(duration: 0.32)) { closing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            withAnimation(BrowserStore.spring) { Preferences.shared.hasOnboarded = true }
        }
    }
}

// MARK: - Tema Uyumlu Arka Plan

private struct OnboardingBackdrop: View {
    let theme: SpaceTheme

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)

            // İnce optik derinlik ışıltısı (açık modda yumuşak beyaz, koyu modda nazik atmosfer)
            RadialGradient(
                colors: [
                    (theme.isLight ? Color.white : theme.accent).opacity(theme.isLight ? 0.55 : 0.22),
                    .clear
                ],
                center: UnitPoint(x: 0.72, y: 0.28),
                startRadius: 20,
                endRadius: 680
            )
            .allowsHitTesting(false)

            LinearGradient(
                colors: [
                    Color.black.opacity(theme.isLight ? 0.0 : 0.14),
                    Color.black.opacity(theme.isLight ? 0.04 : 0.32)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: theme.id)
    }
}

// MARK: - Adım 0: Karşılama Sahnesi

private struct WelcomeStage: View {
    let theme: SpaceTheme
    let onStart: () -> Void
    let onSkip: () -> Void

    @ViewState private var markProgress: Double = 0
    @ViewState private var showCopy = false
    @ViewState private var showActions = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            MiraPlanetMark(isLight: theme.isLight, accent: theme.accent, progress: markProgress, animateOrbit: true)
                .frame(width: 176, height: 176)

            VStack(spacing: 12) {
                Text("Welcome to Mira")
                    .font(.system(size: 44, weight: .bold))
                    .tracking(-1.1)
                Text("A calmer, native browser for Mac.\nLet's tailor your first Space in under a minute.")
                    .font(.system(size: 16))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .foregroundStyle(theme.secondaryForeground)
            }
            .padding(.top, 26)
            .opacity(showCopy ? 1 : 0)
            .offset(y: showCopy ? 0 : 14)

            VStack(spacing: 12) {
                SetupButton(title: "Get Started", prominent: true, large: true, theme: theme, action: onStart)
                    .keyboardShortcut(.defaultAction)

                Button("Skip setup and start browsing", action: onSkip)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.secondaryForeground)
                    .padding(.top, 4)
            }
            .padding(.top, 34)
            .opacity(showActions ? 1 : 0)
            .scaleEffect(showActions ? 1 : 0.96)

            Spacer()
        }
        .padding(.horizontal, 40)
        .onAppear {
            withAnimation(.easeOut(duration: 1.15).delay(0.12)) { markProgress = 1 }
            withAnimation(.spring(response: 0.65, dampingFraction: 0.86).delay(0.45)) { showCopy = true }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.86).delay(0.68)) { showActions = true }
        }
    }
}

/// Mira'nın gerçek logosu (halkalı gezegen + 4 köşeli yıldız):
/// açık temada porselen/mürekkep, koyu temada parlak buz mavisi ve inci tonunda çizilir.
private struct MiraPlanetMark: View, Animatable {
    let isLight: Bool
    let accent: Color
    var progress: Double
    var animateOrbit: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: animateOrbit ? 1.0 / 30.0 : 1.0)) { context in
            let time = animateOrbit ? context.date.timeIntervalSinceReferenceDate : 0
            Canvas { ctx, size in
                let side = min(size.width, size.height)
                let cx = size.width * 0.5
                let cy = size.height * 0.54
                let p = max(0, min(1, progress))
                let r = side * 0.27 * min(1, p * 1.35)
                let tilt: Double = -0.36
                let rx = side * 0.44
                let ry = rx * 0.28

                let ringColor: Color = isLight
                    ? Color(red: 0.09, green: 0.12, blue: 0.18)
                    : Color(red: 0.62, green: 0.92, blue: 1.0)

                // Yumuşak hale
                let haloRect = CGRect(x: cx - r * 1.7, y: cy - r * 1.7, width: r * 3.4, height: r * 3.4)
                ctx.fill(
                    Path(ellipseIn: haloRect),
                    with: .radialGradient(
                        Gradient(colors: [(isLight ? accent : ringColor).opacity(0.22 * p), .clear]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0,
                        endRadius: r * 1.7
                    )
                )

                // 1) Arka yörünge halkası (kürenin arkasında)
                if p > 0.05 {
                    let backEnd = min(1, p * 1.2)
                    var backArc = Path()
                    backArc.addArc(
                        center: .zero,
                        radius: rx,
                        startAngle: .radians(.pi),
                        endAngle: .radians(.pi + .pi * backEnd),
                        clockwise: false
                    )
                    let backTransform = CGAffineTransform(translationX: cx, y: cy)
                        .rotated(by: tilt)
                        .scaledBy(x: 1, y: ry / rx)
                    ctx.stroke(
                        backArc.applying(backTransform),
                        with: .color(ringColor.opacity(isLight ? 0.25 : 0.35)),
                        style: StrokeStyle(lineWidth: side * 0.036, lineCap: .round)
                    )
                }

                // 2) Gezegen küresi
                let sphereRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                let sphereColors: [Color] = isLight
                    ? [Color(red: 0.16, green: 0.20, blue: 0.28), Color(red: 0.07, green: 0.09, blue: 0.14)]
                    : [Color(red: 0.92, green: 0.98, blue: 1.0), Color(red: 0.56, green: 0.87, blue: 1.0)]
                ctx.fill(
                    Path(ellipseIn: sphereRect),
                    with: .linearGradient(
                        Gradient(colors: sphereColors),
                        startPoint: CGPoint(x: cx - r * 0.6, y: cy - r * 0.8),
                        endPoint: CGPoint(x: cx + r * 0.7, y: cy + r * 0.9)
                    )
                )

                // 3) Ön yörünge halkası (kürenin önünden geçer)
                if p > 0.12 {
                    let frontEnd = min(1, (p - 0.12) / 0.88)
                    var frontArc = Path()
                    frontArc.addArc(
                        center: .zero,
                        radius: rx,
                        startAngle: .radians(0),
                        endAngle: .radians(.pi * frontEnd),
                        clockwise: false
                    )
                    let frontTransform = CGAffineTransform(translationX: cx, y: cy)
                        .rotated(by: tilt)
                        .scaledBy(x: 1, y: ry / rx)
                    // Küre ile halka arasında ince ayırıcı boşluk hissi için koyu/açık kenarlık
                    ctx.stroke(
                        frontArc.applying(frontTransform),
                        with: .color(ringColor.opacity(isLight ? 0.92 : 0.95)),
                        style: StrokeStyle(lineWidth: side * 0.044, lineCap: .round)
                    )
                }

                // 4) Sağ üstteki 4 köşeli Mira yıldızı
                if p > 0.45 {
                    let starScale = min(1, (p - 0.45) / 0.55)
                    let bob = animateOrbit ? sin(time * 2.1) * (side * 0.014) : 0
                    let sx = cx + side * 0.29
                    let sy = cy - side * 0.30 + bob
                    let outerR = side * 0.095 * starScale
                    let innerR = outerR * 0.24
                    var star = Path()
                    for i in 0..<8 {
                        let angle = Double(i) * .pi / 4.0
                        let rad = i % 2 == 0 ? outerR : innerR
                        let pt = CGPoint(x: sx + cos(angle) * rad, y: sy + sin(angle) * rad)
                        if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                    }
                    star.closeSubpath()
                    ctx.fill(star, with: .color(isLight ? ringColor : Color(red: 0.72, green: 0.96, blue: 1.0)))
                }
            }
        }
    }
}

// MARK: - Yardımcı Bileşenler

private struct StepHeader: View {
    let title: String
    let detail: String
    let theme: SpaceTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.7)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.system(size: 14.5))
                .lineSpacing(3)
                .foregroundStyle(theme.secondaryForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SectionLabel: View {
    let text: String
    let theme: SpaceTheme

    init(_ text: String, theme: SpaceTheme) {
        self.text = text
        self.theme = theme
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(theme.secondaryForeground)
    }
}

private struct AppearanceSegment: View {
    @Binding var appearance: AppearanceMode
    let theme: SpaceTheme
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppearanceMode.allCases) { mode in
                let selected = appearance == mode
                Button {
                    withAnimation(BrowserStore.spring) { appearance = mode }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 12, weight: .medium))
                        Text(mode.name)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? theme.foreground : theme.secondaryForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.selectedFill)
                                .shadow(color: .black.opacity(theme.isLight ? 0.08 : 0.18), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "appearance", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fieldFill))
    }
}

private struct SidebarStyleSegment: View {
    @Binding var style: SidebarStyle
    let theme: SpaceTheme
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SidebarStyle.allCases) { item in
                let selected = style == item
                Button {
                    withAnimation(BrowserStore.spring) { style = item }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item == .arc ? "sidebar.left" : "rectangle.inset.filled.and.person.filled")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(item == .arc ? "Classic Arc" : "Liquid Glass")
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? theme.foreground : theme.secondaryForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.selectedFill)
                                .shadow(color: .black.opacity(theme.isLight ? 0.08 : 0.18), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "sidebarStyle", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fieldFill))
    }
}

private struct SpaceIconPicker: View {
    @Binding var selected: String
    let theme: SpaceTheme
    private let choices = ["sparkles", "briefcase.fill", "house.fill", "book.fill", "laptopcomputer", "leaf.fill"]

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { symbol in
                Button {
                    withAnimation(BrowserStore.snappy) { selected = symbol }
                } label: {
                    Label(symbol.replacingOccurrences(of: ".fill", with: "").capitalized, systemImage: symbol)
                }
            }
        } label: {
            Image(systemName: selected)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.foreground)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fieldFill))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.foreground.opacity(0.12), lineWidth: 0.7))
        }
        .menuStyle(.borderlessButton)
        .frame(width: 38, height: 38)
        .tooltip("Choose Space icon")
    }
}

private struct ThemeSwatchRow: View {
    @Binding var themeID: String
    let scheme: ColorScheme
    let fg: Color

    var body: some View {
        HStack(spacing: 9) {
            ForEach(SpaceTheme.all.prefix(9)) { item in
                let selected = item.id == themeID
                Button {
                    withAnimation(.easeInOut(duration: 0.38)) { themeID = item.id }
                } label: {
                    Circle()
                        .fill(item.adapted(to: scheme).gradient)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(fg.opacity(0.2), lineWidth: 0.6))
                        .padding(3)
                        .overlay(Circle().strokeBorder(fg.opacity(selected ? 0.9 : 0), lineWidth: 2))
                        .scaleEffect(selected ? 1.08 : 1)
                }
                .buttonStyle(PressableStyle())
                .tooltip(item.name)
            }
        }
    }
}

private struct SetupActionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let done: Bool
    let theme: SpaceTheme
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(done ? theme.accent : theme.foreground)
                    .frame(width: 22)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryForeground)
                }
                Spacer()
            }
            .padding(.horizontal, 13)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(hovering ? theme.hoverFill : theme.tileFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(theme.foreground.opacity(done ? 0.22 : 0.08), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.985))
        .disabled(done)
        .onHover { value in withAnimation(.easeOut(duration: 0.12)) { hovering = value } }
    }
}

private struct SetupKeyCap: View {
    let label: String
    let lit: Bool
    let theme: SpaceTheme

    var body: some View {
        Text(label)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(lit ? (theme.isLight ? Color.white : Color.black) : theme.foreground)
            .frame(width: 52, height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(lit ? theme.foreground : theme.fieldFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(theme.foreground.opacity(lit ? 0 : 0.2), lineWidth: 1)
            )
            .scaleEffect(lit ? 0.94 : 1)
            .shadow(color: theme.accent.opacity(lit ? 0.35 : 0), radius: 12, y: 4)
    }
}

private struct ShortcutHintRow: View {
    let keys: String
    let label: String
    let theme: SpaceTheme

    var body: some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .frame(width: 48, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.fieldFill))
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryForeground)
            Spacer()
        }
    }
}

private struct SetupButton: View {
    let title: String
    var prominent = false
    var large = false
    let theme: SpaceTheme
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: large ? 15 : 13.5, weight: .semibold))
                .foregroundStyle(prominent ? (theme.isLight ? Color.white : Color(red: 0.07, green: 0.08, blue: 0.12)) : theme.foreground)
                .padding(.horizontal, large ? 28 : 18)
                .frame(height: large ? 44 : 36)
                .background(
                    Capsule().fill(
                        prominent
                            ? theme.foreground.opacity(hovering ? 1 : 0.92)
                            : theme.fieldFill.opacity(hovering ? 1.5 : 1)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(theme.foreground.opacity(prominent ? 0 : 0.14), lineWidth: 0.7)
                )
                .contentShape(Capsule())
                .contentTransition(.opacity)
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .onHover { value in withAnimation(.easeOut(duration: 0.12)) { hovering = value } }
        .animation(.easeInOut(duration: 0.2), value: title)
    }
}

// MARK: - Canlı 1:1 Mira Pencere Önizlemesi

private struct LiveMiraPreview: View {
    let theme: SpaceTheme
    let spaceName: String
    let spaceIcon: String
    let sidebarStyle: SidebarStyle
    let searchEngine: SearchEngine
    let blockerOn: Bool
    let step: OnboardingView.Step
    let bookmarkCount: Int
    let isDefault: Bool
    let triedPalette: Bool

    @ViewState private var hovering = false

    private let sampleTabs: [(String, Color)] = [
        ("GitHub - unitybtw/mira", Color(red: 0.18, green: 0.21, blue: 0.26)),
        ("Swift.org", Color(red: 0.94, green: 0.32, blue: 0.22)),
        ("Hacker News", Color(red: 1.0, green: 0.4, blue: 0.0)),
    ]

    var body: some View {
        let fg = theme.foreground
        let isGlassPanel = Theme.usesGlass && sidebarStyle == .glass

        HStack(spacing: isGlassPanel ? 6 : 0) {
            // Kenar çubuğu (Arc bütün veya Liquid Glass panel)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 8, height: 8)
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 8, height: 8)
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 8, height: 8)
                    Spacer()
                    Image(systemName: "arrow.left").font(.system(size: 7)).opacity(0.45)
                    Image(systemName: "arrow.right").font(.system(size: 7)).opacity(0.28)
                    Image(systemName: "arrow.clockwise").font(.system(size: 7)).opacity(0.45)
                }
                .padding(.bottom, 4)

                // Adres hapı
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.system(size: 7)).opacity(0.55)
                    Text(step == .privacy ? (searchEngine.url(for: "").host()?.replacingOccurrences(of: "www.", with: "") ?? "google.com") : "github.com")
                        .font(.system(size: 9))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.fieldFill))

                // 4'lü Favori ızgarası
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(idx == 0 ? theme.selectedFill : theme.tileFill)
                            .frame(height: 28)
                            .overlay {
                                Image(systemName: ["chevron.left.forwardslash.chevron.right", "swift", "doc.text", "key.fill"][idx])
                                    .font(.system(size: 9, weight: .semibold))
                                    .opacity(idx == 0 ? 0.9 : 0.55)
                            }
                    }
                }
                .padding(.top, 2)

                // Space başlığı
                HStack(spacing: 5) {
                    Image(systemName: spaceIcon)
                        .font(.system(size: 8.5, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                    Text(spaceName.isEmpty ? "Personal" : spaceName)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
                .foregroundStyle(fg.opacity(0.75))
                .padding(.top, 6)

                if step.rawValue >= OnboardingView.Step.importWorld.rawValue, bookmarkCount > 0 {
                    previewTabRow("Bookmarks (\(bookmarkCount))", color: Theme.miraRose, icon: "bookmark.fill", selected: false)
                        .transition(.scale(scale: 0.85, anchor: .leading).combined(with: .opacity))
                }

                ForEach(Array(sampleTabs.enumerated()), id: \.offset) { idx, tab in
                    previewTabRow(tab.0, color: tab.1, icon: nil, selected: idx == 0)
                }

                Spacer()

                // Alt SpaceSwitcher
                HStack {
                    Image(systemName: "books.vertical").font(.system(size: 9)).opacity(0.55)
                    Spacer()
                    Image(systemName: spaceIcon).font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(theme.selectedFill))
                    Spacer()
                    Image(systemName: "sparkles").font(.system(size: 9)).opacity(0.65)
                }
            }
            .foregroundStyle(fg)
            .padding(10)
            .frame(width: 158)
            .background {
                if isGlassPanel {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.6))
                }
            }
            .padding(.leading, isGlassPanel ? 6 : 0)
            .padding(.vertical, isGlassPanel ? 6 : 0)

            // Yüzen Web Kartı
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.isLight ? Color.white : Color(red: 0.08, green: 0.09, blue: 0.13))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.black.opacity(theme.isLight ? 0.06 : 0.3), lineWidth: 0.5)
                    )

                // Kart içeriği
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        RoundedRectangle(cornerRadius: 4).fill(theme.accent.opacity(0.22)).frame(width: 64, height: 12)
                        Spacer()
                        if step == .privacy {
                            HStack(spacing: 4) {
                                Image(systemName: blockerOn ? "shield.fill" : "shield.slash")
                                    .font(.system(size: 8.5))
                                Text(blockerOn ? "Protected" : "Off")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(blockerOn ? Color(red: 0.14, green: 0.64, blue: 0.42) : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((blockerOn ? Color.green : Color.gray).opacity(0.14)))
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                    }

                    Text("A calmer window to the web.")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.isLight ? Color(red: 0.08, green: 0.1, blue: 0.16) : Color.white)

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.gradient.opacity(theme.isLight ? 0.85 : 0.65))
                        .frame(height: 82)
                        .overlay {
                            MiraPlanetMark(isLight: theme.isLight, accent: theme.accent, progress: 1, animateOrbit: false)
                                .frame(width: 54, height: 54)
                                .opacity(0.85)
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill((theme.isLight ? Color.black : Color.white).opacity(0.09)).frame(height: 6)
                        Capsule().fill((theme.isLight ? Color.black : Color.white).opacity(0.07)).frame(width: 190, height: 6)
                        Capsule().fill((theme.isLight ? Color.black : Color.white).opacity(0.05)).frame(width: 135, height: 6)
                    }

                    Spacer()
                }
                .padding(16)

                // Adıma özel yüzen katmanlar
                if step == .ready {
                    miniLiquidPalette
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
                if step == .importWorld && isDefault {
                    VStack {
                        Spacer()
                        Label("Links open in Mira", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 26)
                            .background(Capsule().fill(Color(red: 0.14, green: 0.62, blue: 0.38)))
                            .padding(.bottom, 14)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.vertical, 6)
            .padding(.trailing, 6)
        }
        .background(ThemeBackground(theme: theme))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(fg.opacity(0.16), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(theme.isLight ? 0.18 : 0.45), radius: 34, y: 18)
        .rotation3DEffect(.degrees(hovering ? -3 : -6), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
        .onHover { value in withAnimation(BrowserStore.spring) { hovering = value } }
        .animation(.easeInOut(duration: 0.42), value: theme.id)
        .animation(BrowserStore.spring, value: step)
        .animation(BrowserStore.spring, value: sidebarStyle)
        .animation(BrowserStore.spring, value: bookmarkCount)
        .animation(BrowserStore.spring, value: isDefault)
        .animation(BrowserStore.spring, value: triedPalette)
        .animation(BrowserStore.spring, value: blockerOn)
    }

    private func previewTabRow(_ title: String, color: Color, icon: String?, selected: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(color)
                .frame(width: 12, height: 12)
                .overlay {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 6.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            Text(title)
                .font(.system(size: 9.5, weight: selected ? .medium : .regular))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? theme.selectedFill : .clear))
    }

    private var miniLiquidPalette: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: triedPalette ? "equal.circle.fill" : "magnifyingglass")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(triedPalette ? theme.accent : .secondary)
                Text(triedPalette ? "12 * 7" : "Search, enter an address…")
                    .font(.system(size: 10.5))
                    .opacity(triedPalette ? 1 : 0.55)
                Spacer()
                Text("⌘T")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .opacity(0.45)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)

            if triedPalette {
                Divider().opacity(0.4)
                HStack {
                    Text("= 84")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("Copy ↵")
                        .font(.system(size: 9))
                        .opacity(0.55)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
        .foregroundStyle(theme.isLight ? Color(red: 0.08, green: 0.1, blue: 0.16) : Color.white)
        .frame(width: 226)
        .glassBackground(cornerRadius: triedPalette ? 13 : 15)
    }
}
