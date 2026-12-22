import SwiftUI

/// Sayfa açılamayınca boş kartın yerine çıkan ekran: ne olduğu, ne yapılabileceği.
struct PageFailureView: View {
    @ObservedObject var tab: BrowserTab
    let failure: PageFailure
    @ObservedObject private var connectivity = Connectivity.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Rectangle().fill(scheme == .dark ? Color(white: 0.11) : .white)

            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: failure.icon)
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(height: 40)
                    // Yeniden denenip yine açılamazsa simge kıpırdar: düğmenin çalıştığı belli olur.
                    .symbolEffect(.bounce, value: failure.id)

                Text(failure.title)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .padding(.top, 18)
                Text(failure.message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .padding(.top, 8)

                HStack(spacing: 8) {
                    if failure.kind == .certificate, tab.canStepBack {
                        GlassActionButton(title: "Go Back", systemImage: "arrow.left", prominent: true) { tab.goBack() }
                        GlassActionButton(title: "Try Again") { tab.reload() }
                    } else {
                        GlassActionButton(title: tab.isLoading ? "Loading…" : retryTitle, systemImage: "arrow.clockwise", prominent: true) {
                            tab.reload()
                        }
                        .disabled(tab.isLoading)
                    }
                    secondaryAction
                }
                .padding(.top, 22)

                if let code = failure.code {
                    Text(code)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                        .padding(.top, 26)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440, alignment: .leading)
            .padding(32)
        }
        .contentShape(Rectangle())
        .onChange(of: connectivity.isOnline) { _, isOnline in
            guard isOnline else { return }
            reopen()
        }
        .onAppear {
            // Sekme arka plandayken bağlantı geri gelmiş olabilir.
            if connectivity.isOnline { reopen(onlyIfStale: true) }
        }
    }

    private var retryTitle: String { failure.kind == .crashed ? "Reload Page" : "Try Again" }

    @ViewBuilder
    private var secondaryAction: some View {
        switch failure.kind {
        case .notFound:
            GlassActionButton(title: "Search for “\(shortHost)”", systemImage: "magnifyingglass") {
                tab.load(URLInput.searchURL(for: failure.host))
            }
        case .blocked:
            GlassActionButton(title: "Turn Off Blocker for This Site") {
                guard let host = failure.url.host() else { return }
                SitePermissions.shared.setBlocker(false, for: host)
                ContentBlocker.shared.apply(to: tab.webView, host: host)
                tab.reload()
            }
        default:
            if let url = failure.unencryptedURL {
                GlassActionButton(title: "Open Without Encryption") { tab.load(url) }
                    .tooltip("Others on the network could see this page and what you type on it")
            }
        }
    }

    private var shortHost: String {
        failure.host.count > 28 ? String(failure.host.prefix(27)) + "…" : failure.host
    }

    private func reopen(onlyIfStale: Bool = false) {
        guard failure.kind == .offline, !tab.isLoading else { return }
        if onlyIfStale, Date().timeIntervalSince(failure.date) < 3 { return }
        tab.reload()
    }
}
