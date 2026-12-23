import Security
import SwiftUI
import WebKit

/// Adres çubuğundaki kilit simgesi: bağlantı durumunu gösterir, tıklayınca site paneli açılır.
struct SiteInfoButton: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @Binding var isPresented: Bool
    @ViewState private var isHovered = false

    var body: some View {
        let security = SiteSecurity(tab: tab)
        Button { isPresented.toggle() } label: {
            Image(systemName: security.icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(security.isWarning ? Color.orange : store.theme.secondaryForeground)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered || isPresented ? store.theme.hoverFill : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Site information and permissions")
    }
}

/// Bağlantının güvenlik özeti.
struct SiteSecurity {
    let isSecure: Bool
    let isWarning: Bool
    let title: String
    let detail: String
    let icon: String

    @MainActor
    init(tab: BrowserTab) {
        // Açılamayan sayfa için kilit gösterilmez: ortada güvenli bir bağlantı yok.
        if let failure = tab.failure {
            isSecure = false
            isWarning = failure.kind == .certificate
            title = isWarning ? "Connection isn't secure" : "Page didn't open"
            detail = isWarning ? "This site's certificate can't be trusted, so nothing was sent to it." : "There's no connection to this site right now."
            icon = isWarning ? "lock.slash.fill" : "globe"
            return
        }
        let url = tab.displayURL
        switch url?.scheme {
        case "https":
            if tab.webView.url != nil, !tab.webView.hasOnlySecureContent {
                isSecure = false; isWarning = true
                title = "Connection isn't fully secure"
                detail = "Some parts of this page load without encryption."
                icon = "lock.trianglebadge.exclamationmark"
            } else {
                isSecure = true; isWarning = false
                title = "Connection is secure"
                detail = "Information you send to this site is encrypted."
                icon = "lock.fill"
            }
        case "http":
            isSecure = false; isWarning = true
            title = "Connection isn't secure"
            detail = "Don't enter passwords or card details on this site; they're sent without encryption."
            icon = "exclamationmark.triangle.fill"
        case "file":
            isSecure = true; isWarning = false
            title = "Local file"
            detail = "This page was opened from a file on your computer."
            icon = "doc.fill"
        default:
            isSecure = true; isWarning = false
            title = "Mira page"
            detail = ""
            icon = "info.circle"
        }
    }
}

/// Arc/Chrome'daki site paneli, Denetim Merkezi düzeninde: üstte site ve bağlantı durumu,
/// ortada izin ve görünüm kutucukları, altta yakınlaştırma, Boost ve site verileri.
struct SiteInfoPanel: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var permissions = SitePermissions.shared
    @ObservedObject private var styles = SiteStyles.shared
    @Environment(\.dismiss) private var dismiss
    @ViewState private var zoom: CGFloat = 1
    @ViewState private var needsReload = false
    @ViewState private var dataState: DataState = .unknown
    @ViewState private var confirmsClear = false
    @ViewState private var showsCertificate = false

    enum DataState: Equatable { case unknown, none, some(Int), cleared }

    private var host: String { tab.url?.host() ?? tab.displayURL?.host() ?? "" }
    private var displayHost: String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }

    var body: some View {
        let security = SiteSecurity(tab: tab)
        VStack(alignment: .leading, spacing: 0) {
            header(security)
                .padding(16)

            if !host.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    tiles
                    popupRow
                    downloadRow
                    zoomRow
                    actionRows
                    if needsReload {
                        GlassActionButton(title: "Reload to apply changes", systemImage: "arrow.clockwise",
                                          prominent: true, fullWidth: true) {
                            tab.reload()
                            withAnimation(BrowserStore.snappy) { needsReload = false }
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.primary)
        .frame(width: 330)
        .environment(\.colorScheme, store.colorScheme)
        .animation(BrowserStore.snappy, value: needsReload)
        .onAppear {
            zoom = tab.webView.pageZoom
            Task { await countData() }
        }
    }

    // MARK: Başlık

    private func header(_ security: SiteSecurity) -> some View {
        HStack(alignment: .center, spacing: 12) {
            FaviconView(tab: tab, size: 22)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.primary.opacity(0.06))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
                )
            VStack(alignment: .leading, spacing: 5) {
                Text(displayHost.isEmpty ? tab.title : displayHost)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.head)
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { showsCertificate.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: security.icon)
                            .font(.system(size: 9, weight: .bold))
                        Text(security.title)
                            .font(.system(size: 11, weight: .semibold))
                        if !security.detail.isEmpty {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7.5, weight: .bold))
                                .rotationEffect(.degrees(showsCertificate ? 180 : 0))
                        }
                    }
                    .foregroundStyle(security.isWarning ? Color.orange : Color.green)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill((security.isWarning ? Color.orange : Color.green).opacity(0.14)))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .disabled(security.detail.isEmpty)
                if showsCertificate {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(security.detail)
                        if let issuer = certificateSummary {
                            Text("Certificate: \(issuer)").lineLimit(1)
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Kutucuklar

    private var tiles: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach([MediaDevice.camera, .microphone, .location], id: \.self) { device in
                PermissionTile(device: device, host: host)
            }
            SiteTile(icon: "curlybraces", title: "JavaScript",
                     isOn: permissions.isJavaScriptEnabled(for: host), color: .blue) {
                permissions.setJavaScript(!permissions.isJavaScriptEnabled(for: host), for: host)
                markReload()
            }
            SiteTile(icon: "shield.lefthalf.filled", title: "Blocker",
                     isOn: store.isBlockerEnabled && permissions.isBlockerEnabled(for: host), color: .indigo,
                     isDisabled: !store.isBlockerEnabled) {
                permissions.setBlocker(!permissions.isBlockerEnabled(for: host), for: host)
                store.blockerSettingsChanged()
                markReload()
            }
            SiteTile(icon: "moon.fill", title: "Dark", isOn: styles.isDark(for: host), color: .purple) {
                styles.setDark(!styles.isDark(for: host), for: host)
            }
        }
    }

    // MARK: Açılır pencereler ve indirmeler

    /// Yalnızca site pencere açmayı denediyse ya da izinliyse görünür.
    @ViewBuilder
    private var popupRow: some View {
        let isAllowed = permissions.allowsPopups(for: host)
        let blocked = tab.blockedPopups.count
        if isAllowed || blocked > 0 {
            switchRow("Pop-ups", icon: "macwindow.on.rectangle", status: isAllowed ? "Allowed" : "\(blocked) blocked", isOn: isAllowed) {
                if $0 { tab.allowPopups() } else { permissions.setPopups(false, for: host) }
            }
        }
    }

    /// Yalnızca bu site için bir karar verildiyse görünür.
    @ViewBuilder
    private var downloadRow: some View {
        if let isAllowed = permissions.state(of: .downloads, for: host) {
            switchRow("Auto downloads", icon: "arrow.down.circle", status: isAllowed ? "Allowed" : "Blocked", isOn: isAllowed) {
                permissions.set($0, for: host, devices: [.downloads])
            }
        }
    }

    private func switchRow(_ title: String, icon: String, status: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
            Spacer()
            Text(status)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Toggle(title, isOn: Binding(get: { isOn }, set: set))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.06)))
    }

    // MARK: Yakınlaştırma

    private var zoomRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text("Zoom")
            Spacer()
            HStack(spacing: 0) {
                StepButton(systemName: "minus") { tab.zoom(by: -1); zoom = tab.webView.pageZoom }
                Button { tab.resetZoom(); zoom = tab.webView.pageZoom } label: {
                    Text("\(Int((zoom * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .frame(width: 48)
                }
                .buttonStyle(.plain)
                .tooltip("Reset to 100%")
                StepButton(systemName: "plus") { tab.zoom(by: 1); zoom = tab.webView.pageZoom }
            }
            .padding(3)
            .background(Capsule().fill(.primary.opacity(0.06)))
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.06)))
        .animation(.snappy, value: zoom)
    }

    // MARK: Boost ve veriler

    private var actionRows: some View {
        let boost = styles.boost(for: host)
        let isBoosted = boost.isActive && boost.isEnabled
        return VStack(spacing: 0) {
            PanelRow {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(AngularGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple, .pink], center: .center))
                    Image(systemName: "paintbrush.pointed.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 24, height: 24)
            } title: {
                Text("Boost")
            } subtitle: {
                Text(isBoosted ? "This site is customized" : "Colors, fonts, hidden elements")
            } trailing: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                dismiss()
                store.toggleBoost(tab)
            }

            Divider().padding(.leading, 46).opacity(0.6)

            PanelRow {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.gray.opacity(0.25))
                    Image(systemName: "externaldrive.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 24, height: 24)
            } title: {
                Text("Website data")
            } subtitle: {
                Text(confirmsClear ? "You'll be signed out of this site" : dataDescription)
            } trailing: {
                if dataState != .cleared && dataState != .none {
                    GlassActionButton(title: confirmsClear ? "Delete" : "Clear",
                                      prominent: confirmsClear, role: confirmsClear ? .destructive : nil) {
                        if confirmsClear { clearData() } else { withAnimation(BrowserStore.snappy) { confirmsClear = true } }
                    }
                    .contentTransition(.interpolate)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.06)))
    }

    @ViewBuilder
    private var footer: some View {
        let hasSettings = permissions.hosts.contains(SitePermissions.key(host))
            || SiteZoom.hosts.contains(where: { SitePermissions.key($0) == SitePermissions.key(host) })
        if hasSettings {
            HStack {
                Spacer()
                Button("Reset this site's settings") {
                    permissions.remove(host: host)
                    store.blockerSettingsChanged()
                    zoom = 1
                    tab.resetZoom()
                    markReload()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
                Spacer()
            }
        }
    }

    private var certificateSummary: String? {
        guard tab.failure == nil, let trust = tab.webView.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else { return nil }
        return SecCertificateCopySubjectSummary(leaf) as String?
    }

    private var dataDescription: String {
        switch dataState {
        case .unknown: "Calculating…"
        case .none: "This site stores no data"
        case .some: "Stores data on this Mac"
        case .cleared: "Cleared"
        }
    }

    private func markReload() {
        withAnimation(BrowserStore.snappy) { needsReload = true }
    }

    private func matchingRecords() async -> [WKWebsiteDataRecord] {
        let store = tab.webView.configuration.websiteDataStore
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        return records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
    }

    private func countData() async {
        let records = await matchingRecords()
        dataState = records.isEmpty ? .none : .some(records.count)
    }

    private func clearData() {
        Task {
            let records = await matchingRecords()
            await tab.webView.configuration.websiteDataStore.removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records
            )
            withAnimation(BrowserStore.snappy) {
                dataState = .cleared
                confirmsClear = false
            }
            store.showToast("Deleted data for \(displayHost)", icon: "trash")
            markReload()
        }
    }
}

/// Panelde simge, başlık, alt başlık ve sağda bir denetim taşıyan satır.
private struct PanelRow<Icon: View, Title: View, Subtitle: View, Trailing: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let title: Title
    @ViewBuilder let subtitle: Subtitle
    @ViewBuilder let trailing: Trailing
    @ViewState private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                title.font(.system(size: 13))
                subtitle
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 50)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(isHovering ? 0.04 : 0)))
        .onHover { isHovering = $0 }
    }
}

/// Denetim Merkezi tarzı kutucuk: açıkken renkli daire, kapalıyken gri.
private struct SiteTile: View {
    let icon: String
    let title: String
    let isOn: Bool
    let color: Color
    var status: String? = nil
    var isDisabled = false
    let action: () -> Void
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOn ? .white : Color.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(isOn ? color : Color.primary.opacity(0.09)))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                    Text(status ?? (isOn ? "On" : "Off"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(store.theme.tileFill)
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.primary.opacity(isHovering ? 0.04 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
        .onHover { isHovering = $0 }
        .animation(.snappy(duration: 0.22), value: isOn)
        .animation(.snappy(duration: 0.22), value: status)
    }
}

/// Kamera, mikrofon, konum: tıklayınca Sor → İzin Ver → Engelle arasında döner.
private struct PermissionTile: View {
    let device: MediaDevice
    let host: String
    @ObservedObject private var permissions = SitePermissions.shared

    var body: some View {
        let state = permissions.savedState(of: device, for: host)
        let tint = Color(red: device.tint.red, green: device.tint.green, blue: device.tint.blue)
        SiteTile(icon: state == false ? device.icon.replacingOccurrences(of: ".fill", with: ".slash.fill") : device.icon,
                 title: device.name,
                 isOn: state == true,
                 color: tint,
                 status: state == true ? "Allowed" : state == false ? "Blocked" : "Ask") {
            switch state {
            case .none: permissions.set(true, for: host, devices: [device])
            case .some(true): permissions.set(false, for: host, devices: [device])
            case .some(false): permissions.clear(device, for: host)
            }
        }
        .tooltip("Click to change: Ask → Allow → Block")
    }
}

private struct StepButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Çeviri

/// Adres çubuğundaki çeviri düğmesi: sayfa başka dildeyse görünür, çevrilirken ilerleme gösterir.
struct TranslateButton: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var translator = PageTranslator.shared
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var showsPanel = false
    @ViewState private var isHovered = false

    var body: some View {
        let phase = translator.phase(of: tab)
        Button { showsPanel.toggle() } label: {
            ZStack {
                switch phase {
                case .translating(let done, let total):
                    ProgressRing(progress: total > 0 ? Double(done) / Double(total) : 0.05, color: store.theme.foreground)
                        .frame(width: 13, height: 13)
                default:
                    Image(systemName: "translate")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(phase == .translated ? store.theme.accent : store.theme.foreground)
                }
            }
            .frame(width: 22, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered || showsPanel ? store.theme.hoverFill : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip(phase == .translated ? "Translation options" : "Translate page (⌥⌘T)")
        .popover(isPresented: $showsPanel, arrowEdge: .trailing) {
            TranslatePanel(tab: tab)
                .environmentObject(store)
        }
    }
}

struct TranslatePanel: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var translator = PageTranslator.shared
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let phase = translator.phase(of: tab)
        let source = translator.detected[tab.id]
        let sourceCode = source?.languageCode?.identifier ?? ""
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "translate")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(for: phase))
                        .font(.system(size: 14, weight: .semibold))
                    HStack(spacing: 5) {
                        Text(source.map(PageTranslator.name) ?? "Detected language")
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold))
                        Text(PageTranslator.name(of: translator.targetLanguage))
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
            }

            switch phase {
            case .translating(let done, let total):
                ProgressView(value: total > 0 ? Double(done) / Double(total) : 0)
                    .progressViewStyle(.linear)
                    .animation(.easeOut(duration: 0.25), value: done)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            default:
                EmptyView()
            }

            if !sourceCode.isEmpty {
                Toggle("Always translate \(source.map(PageTranslator.name) ?? "")", isOn: Binding(
                    get: { translator.alwaysTranslate.contains(sourceCode) },
                    set: { translator.setAlwaysTranslate(sourceCode, $0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))
            }

            HStack {
                Text("Translation happens on this Mac; text is never sent to a server.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                actionButton(for: phase)
            }
        }
        .padding(16)
        .frame(width: 320)
        .animation(BrowserStore.snappy, value: phase)
    }

    @ViewBuilder
    private func actionButton(for phase: PageTranslator.Phase) -> some View {
        switch phase {
        case .translated, .translating:
            GlassActionButton(title: "Original", prominent: false) { translator.showOriginal(tab) }
        case .idle, .failed:
            GlassActionButton(title: "Translate", prominent: true) { translator.translate(tab) }
        }
    }

    private func title(for phase: PageTranslator.Phase) -> String {
        switch phase {
        case .idle: "Translate this page?"
        case .translating: "Translating…"
        case .translated: "Page translated"
        case .failed: "Couldn't translate"
        }
    }
}
