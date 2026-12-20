import SwiftUI

/// İlk açılışta tüm pencereyi kaplayan karşılama ve kurulum akışı (Arc ve Dia'daki gibi).
/// Gece göğünde Mira yıldızı çizilir; sonraki adımlarda sağdaki küçük Mira penceresi
/// yapılan seçimlere göre canlı olarak şekillenir.
struct OnboardingView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var step: Step = .welcome
    @ViewState private var forward = true
    @ViewState private var spaceName = ""
    @ViewState private var themeID = SpaceTheme.all[0].id
    @ViewState private var imported: [String: Int] = [:]
    @ViewState private var isDefault = Preferences.shared.isDefaultBrowser
    @ViewState private var triedPalette = false
    @ViewState private var closing = false

    enum Step: Int, CaseIterable {
        case welcome, space, bookmarks, defaultBrowser, palette, ready
    }

    var body: some View {
        ZStack {
            NightSky()

            Group {
                if step == .welcome {
                    WelcomeStep { go(.space) }
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.04))))
                } else {
                    stage
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
        .scaleEffect(closing ? 1.05 : 1)
        .opacity(closing ? 0 : 1)
        .onAppear {
            spaceName = store.currentSpace.name
            themeID = store.currentSpace.themeID
        }
        // ⌘T adımı: kullanıcı kısayola gerçekten basınca komut çubuğu açılır; burada fark edilip kapatılır.
        .onChange(of: store.isPaletteVisible) {
            guard store.isPaletteVisible else { return }
            store.hidePalette()
            if step == .palette {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { triedPalette = true }
            }
        }
    }

    // MARK: - Sahne

    private var stage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)
            HStack(alignment: .center, spacing: 56) {
                ZStack(alignment: .topLeading) {
                    content
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .offset(x: forward ? 40 : -40).combined(with: .opacity),
                            removal: .offset(x: forward ? -40 : 40).combined(with: .opacity)))
                }
                .frame(width: 380, alignment: .topLeading)
                .frame(minHeight: 340, alignment: .topLeading)

                PreviewWindow(theme: SpaceTheme.named(themeID).adapted(to: colorScheme), spaceName: spaceName,
                              step: step, bookmarkCount: imported.values.reduce(0, +), isDefault: isDefault,
                              triedPalette: triedPalette)
                    .frame(width: 440, height: 300)
            }
            Spacer(minLength: 40)
            footer
                .padding(.horizontal, 44)
                .padding(.bottom, 34)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: EmptyView()
        case .space:
            VStack(alignment: .leading, spacing: 28) {
            StepText(title: "Make your first space", detail: "Spaces keep the parts of your day apart, each with its own tabs and color. Start with one; add more any time.")
            VStack(alignment: .leading, spacing: 18) {
                TextField("Name", text: $spaceName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Onboard.cream)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.12)))
                    .onSubmit { next() }
                ColorRow(themeID: $themeID, scheme: colorScheme)
            }
            }
        case .bookmarks:
            VStack(alignment: .leading, spacing: 28) {
            StepText(title: "Bring your bookmarks", detail: "Mira copies them from the browsers on this Mac. Nothing is sent anywhere.")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(BookmarkStore.chromiumSources, id: \.name) { source in
                    ImportRow(name: source.name, count: imported[source.name]) {
                        let count = BookmarkStore.shared.importChromium(from: source.url, source: source.name)
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { imported[source.name] = count }
                    }
                }
                ImportRow(name: "Safari or another browser", detail: "From an exported .html file", count: imported["file"]) {
                    let before = BookmarkStore.shared.bookmarks.count
                    store.importBookmarksFromFile()
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                        imported["file"] = max(0, BookmarkStore.shared.bookmarks.count - before)
                    }
                }
            }
            }
        case .defaultBrowser:
            VStack(alignment: .leading, spacing: 28) {
            StepText(title: "Open links in Mira", detail: "Make Mira your default browser and links from Mail, Messages and other apps open here.")
            Group {
                if isDefault {
                    Label("Mira is your default browser", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Onboard.cream)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(Capsule().fill(.white.opacity(0.1)))
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    OnboardButton(title: "Make Mira the Default", prominent: true) {
                        Task {
                            await Preferences.shared.makeDefaultBrowser()
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { isDefault = Preferences.shared.isDefaultBrowser }
                        }
                    }
                }
            }
            }
        case .palette:
            VStack(alignment: .leading, spacing: 28) {
            StepText(title: "Everything starts with ⌘T", detail: "Type an address, search, find an open tab, do math or convert units. Try it now.")
            HStack(spacing: 10) {
                KeyCap(label: "⌘", lit: triedPalette)
                KeyCap(label: "T", lit: triedPalette)
                if triedPalette {
                    Label("That's it", systemImage: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Onboard.cream)
                        .padding(.leading, 8)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            }
        case .ready:
            StepText(title: "You're all set", detail: "Press ⌘S to hide the sidebar, ⌘E to ask Mira AI about a page, and ⌘/ to see every shortcut.")
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 7) {
                ForEach(Step.allCases.dropFirst(), id: \.rawValue) { item in
                    Capsule()
                        .fill(Onboard.cream.opacity(item == step ? 0.95 : item.rawValue < step.rawValue ? 0.45 : 0.18))
                        .frame(width: item == step ? 20 : 7, height: 7)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: step)
            Spacer()
            if step.rawValue > Step.space.rawValue {
                OnboardButton(title: "Back") { go(Step(rawValue: step.rawValue - 1) ?? .space) }
            }
            OnboardButton(title: continueTitle, prominent: true) { next() }
                .keyboardShortcut(.defaultAction)
        }
    }

    private var continueTitle: String {
        switch step {
        case .bookmarks where imported.isEmpty: "Skip"
        case .defaultBrowser where !isDefault: "Not Now"
        case .palette where !triedPalette: "Skip"
        case .ready: "Start Browsing"
        default: "Continue"
        }
    }

    // MARK: - Gezinme

    private func next() {
        switch step {
        case .space:
            let name = spaceName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { store.renameSpace(store.currentSpaceID, to: name) }
            store.setTheme(themeID, for: store.currentSpaceID)
            go(.bookmarks)
        case .ready:
            finish()
        default:
            if let following = Step(rawValue: step.rawValue + 1) { go(following) }
        }
    }

    private func go(_ target: Step) {
        forward = target.rawValue >= step.rawValue
        withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { step = target }
    }

    private func finish() {
        withAnimation(.easeIn(duration: 0.35)) { closing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { Preferences.shared.hasOnboarded = true }
        }
    }
}

// MARK: - Renkler

enum Onboard {
    static let night = Color(red: 0.07, green: 0.06, blue: 0.14)
    static let night2 = Color(red: 0.12, green: 0.09, blue: 0.22)
    static let cream = Color(red: 0.965, green: 0.945, blue: 1)
}

// MARK: - Karşılama

private struct WelcomeStep: View {
    let start: () -> Void
    @ViewState private var drawn = false
    @ViewState private var showsText = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            DrawnMark(progress: drawn ? 1 : 0)
                .frame(width: 220, height: 220)
            VStack(spacing: 12) {
                Text("Welcome to Mira")
                    .font(.system(size: 46, weight: .bold))
                    .tracking(-1)
                Text("A browser for the Mac. Let's set it up; it takes a minute.")
                    .font(.system(size: 16))
                    .opacity(0.65)
            }
            .foregroundStyle(Onboard.cream)
            .padding(.top, 28)
            .opacity(showsText ? 1 : 0)
            .offset(y: showsText ? 0 : 16)
            OnboardButton(title: "Get Started", prominent: true, large: true, action: start)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 36)
                .opacity(showsText ? 1 : 0)
                .scaleEffect(showsText ? 1 : 0.94)
            Spacer()
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.3).delay(0.2)) { drawn = true }
            withAnimation(.spring(response: 0.7, dampingFraction: 0.85).delay(1.0)) { showsText = true }
        }
    }
}

/// Logodaki yıldız: yörünge çizilerek belirir, küre içten büyür.
private struct DrawnMark: View, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let orbit = Ellipse().size(width: size, height: size * 0.36).offset(y: size * 0.32)
            let sphere = size * 0.56 * min(1, progress * 1.5)
            ZStack {
                Circle()
                    .fill(Theme.miraPeach.opacity(0.35))
                    .frame(width: sphere * 1.5, height: sphere * 1.5)
                    .blur(radius: size * 0.12)
                orbit.trim(from: 0.5, to: 0.5 + 0.5 * progress)
                    .stroke(Color(red: 0.73, green: 0.68, blue: 1).opacity(0.5), style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round))
                    .rotationEffect(.degrees(-18))
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.89, blue: 0.74), Theme.miraPeach, Theme.miraRose],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: sphere, height: sphere)
                orbit.trim(from: 0, to: 0.5 * progress)
                    .stroke(Theme.miraViolet, style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round))
                    .rotationEffect(.degrees(-18))
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Gece göğü

private struct NightSky: View {
    private static let stars: [(x: Double, y: Double, r: Double, phase: Double)] = {
        var seed: UInt64 = 7
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(UInt32.max >> 1)
        }
        return (0..<90).map { _ in (next(), next(), 0.6 + next() * 1.4, next() * 6.28) }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                for star in Self.stars {
                    let opacity = 0.2 + 0.4 * (0.5 + 0.5 * sin(time * 0.9 + star.phase))
                    let rect = CGRect(x: star.x * size.width, y: star.y * size.height, width: star.r * 2, height: star.r * 2)
                    canvas.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.91, green: 0.89, blue: 1).opacity(opacity)))
                }
            }
        }
        .background(RadialGradient(colors: [Onboard.night2, Onboard.night], center: UnitPoint(x: 0.3, y: 0.2),
                                   startRadius: 0, endRadius: 1100))
        .ignoresSafeArea()
    }
}

// MARK: - Parçalar

private struct StepText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.system(size: 15))
                .lineSpacing(3)
                .opacity(0.65)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Onboard.cream)
    }
}

private struct OnboardButton: View {
    let title: String
    var prominent = false
    var large = false
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: large ? 15 : 13.5, weight: .semibold))
                .foregroundStyle(prominent ? Onboard.night : Onboard.cream)
                .padding(.horizontal, large ? 26 : 18)
                .frame(height: large ? 44 : 36)
                .background(Capsule().fill(prominent ? Onboard.cream.opacity(hovering ? 1 : 0.92) : .white.opacity(hovering ? 0.14 : 0.08)))
                .contentShape(Capsule())
                .contentTransition(.opacity)
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .onHover { value in withAnimation(.easeOut(duration: 0.12)) { hovering = value } }
        .animation(.easeInOut(duration: 0.2), value: title)
    }
}

private struct ColorRow: View {
    @Binding var themeID: String
    let scheme: ColorScheme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(SpaceTheme.all.prefix(8)) { theme in
                let selected = theme.id == themeID
                Button {
                    withAnimation(.easeInOut(duration: 0.35)) { themeID = theme.id }
                } label: {
                    Circle()
                        .fill(theme.adapted(to: scheme).gradient)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                        .padding(3)
                        .overlay(Circle().strokeBorder(Onboard.cream.opacity(selected ? 0.95 : 0), lineWidth: 2))
                        .scaleEffect(selected ? 1.08 : 1)
                }
                .buttonStyle(PressableStyle())
                .help(theme.name)
            }
        }
    }
}

private struct ImportRow: View {
    let name: String
    var detail: String? = nil
    let count: Int?
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: count == nil ? "square.and.arrow.down" : "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 20)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 14, weight: .medium))
                    if let count {
                        Text(count == 0 ? "No new bookmarks" : "\(count) bookmarks added")
                            .font(.system(size: 12)).opacity(0.6)
                    } else if let detail {
                        Text(detail).font(.system(size: 12)).opacity(0.6)
                    }
                }
                Spacer()
            }
            .foregroundStyle(Onboard.cream)
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hovering ? 0.12 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .disabled(count != nil)
        .onHover { value in withAnimation(.easeOut(duration: 0.12)) { hovering = value } }
    }
}

private struct KeyCap: View {
    let label: String
    let lit: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(lit ? Onboard.night : Onboard.cream)
            .frame(width: 54, height: 54)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(lit ? Theme.miraPeach : .white.opacity(0.1)))
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(lit ? 0 : 0.18))
            }
            .scaleEffect(lit ? 0.94 : 1)
            .shadow(color: Theme.miraPeach.opacity(lit ? 0.5 : 0), radius: 14)
    }
}

// MARK: - Canlı önizleme

/// Sağdaki küçük Mira penceresi: rengi, adı ve adıma göre içeriği değişir.
private struct PreviewWindow: View {
    let theme: SpaceTheme
    let spaceName: String
    let step: OnboardingView.Step
    let bookmarkCount: Int
    let isDefault: Bool
    let triedPalette: Bool

    private let tabs: [(String, Color)] = [
        ("The slow art of bread", Color(red: 0.88, green: 0.48, blue: 0.24)),
        ("Weekend playlist", Color(red: 0.18, green: 0.66, blue: 0.4)),
        ("Inbox", Color(red: 0.9, green: 0.28, blue: 0.3)),
    ]

    var body: some View {
        let fg = theme.foreground
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) {
                        Circle().fill($0).frame(width: 8, height: 8)
                    }
                }
                .padding(.bottom, 6)
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.fieldFill).frame(height: 20)
                Text(spaceName.isEmpty ? "Space" : spaceName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(fg.opacity(0.6))
                    .lineLimit(1)
                    .padding(.top, 6)
                    .contentTransition(.opacity)
                if step.rawValue >= OnboardingView.Step.bookmarks.rawValue, bookmarkCount > 0 {
                    row("Bookmarks", color: Theme.miraRose, icon: "bookmark.fill", fg: fg, selected: false)
                        .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                }
                ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                    row(tab.0, color: tab.1, icon: nil, fg: fg, selected: index == 0)
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 140)

            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white)
                VStack(alignment: .leading, spacing: 7) {
                    Text("The slow art of bread")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.1, blue: 0.18))
                    RoundedRectangle(cornerRadius: 7)
                        .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.88, blue: 0.8), Color(red: 0.93, green: 0.72, blue: 0.58)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 70)
                    ForEach(0..<4) { index in
                        Capsule().fill(.black.opacity(0.08)).frame(width: index == 3 ? 110 : nil, height: 6)
                    }
                    Spacer()
                }
                .padding(14)

                if step == .palette {
                    miniPalette
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                if step == .defaultBrowser {
                    linkBadge
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding([.vertical, .trailing], 6)
        }
        .background(theme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: 40, y: 24)
        .rotation3DEffect(.degrees(-8), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        .animation(.easeInOut(duration: 0.45), value: theme.id)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: step)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: bookmarkCount)
    }

    private func row(_ title: String, color: Color, icon: String?, fg: Color, selected: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 11, height: 11)
                .overlay { if let icon { Image(systemName: icon).font(.system(size: 6, weight: .bold)).foregroundStyle(.white) } }
            Text(title).font(.system(size: 9.5)).foregroundStyle(fg).lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? theme.selectedFill : .clear))
    }

    private var miniPalette: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: triedPalette ? "equal" : "magnifyingglass").font(.system(size: 9, weight: .semibold))
                Text(triedPalette ? "12 * 7" : "Search or enter address").font(.system(size: 10))
                    .opacity(triedPalette ? 1 : 0.45)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            if triedPalette {
                Divider()
                HStack {
                    Text("84").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("↵").font(.system(size: 9)).opacity(0.4)
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .transition(.opacity)
            }
        }
        .foregroundStyle(Color(red: 0.11, green: 0.1, blue: 0.18))
        .frame(width: 200)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white).shadow(color: .black.opacity(0.2), radius: 14, y: 6))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.black.opacity(0.06)))
    }

    private var linkBadge: some View {
        VStack {
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: isDefault ? "checkmark.circle.fill" : "link")
                    .contentTransition(.symbolEffect(.replace))
                Text(isDefault ? "Links open in Mira" : "A link from Messages")
                    .contentTransition(.opacity)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(isDefault ? Color(red: 0.16, green: 0.62, blue: 0.36) : Theme.miraRose))
            .padding(.bottom, 14)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: isDefault)
    }
}
