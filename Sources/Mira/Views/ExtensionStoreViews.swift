import SwiftUI

/// Mağaza düğmesinin tek hâli: Add, ilerleme, Added ya da Update. Ayarlar'da ve mağaza sayfasında aynı davranır.
struct ExtensionInstallButton: View {
    let origin: ExtensionOrigin
    var title = "Add"
    @ObservedObject private var market = ExtensionStore.shared
    @ObservedObject private var extensions = ExtensionManager.shared

    var body: some View {
        Group {
            switch market.activities[origin] {
            case .downloading(let value):
                ProgressView(value: value)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .accessibilityLabel("Downloading")
            case .installing:
                ProgressView().controlSize(.small)
            case .failed, nil:
                if market.updates[origin] != nil {
                    button("Update")
                } else if extensions.installed(from: origin) != nil {
                    Label("Added", systemImage: "checkmark")
                        .foregroundStyle(.secondary)
                } else {
                    button(market.activities[origin] == nil ? title : "Try Again")
                }
            }
        }
        .transition(.opacity)
    }

    private func button(_ title: String) -> some View {
        Button(title) { market.install(origin) }
    }
}

/// Firefox ya da Chrome mağazasında bir eklentinin sayfası açıkken altta çıkan çubuk. Mağazaların kendi düğmesi
/// Mira'da çalışmadığından eklenti buradan eklenir.
struct ExtensionStoreBar: View {
    let origin: ExtensionOrigin
    let pageTitle: String
    @ObservedObject private var market = ExtensionStore.shared
    @ObservedObject private var extensions = ExtensionManager.shared

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let item = extensions.installed(from: origin) {
                    ExtensionIcon(item: item, size: 24)
                } else {
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: 300, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            if let item = extensions.installed(from: origin), item.context.optionsPageURL != nil {
                Button("Options") { extensions.openOptions(item) }
            }
            ExtensionInstallButton(origin: origin, title: "Add to Mira")
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .glassBackground(cornerRadius: 22)
        .animation(BrowserStore.snappy, value: market.activities[origin])
    }

    /// "Dark Reader - Chrome Web Store", "Dark Reader – Get this Extension for 🦊 Firefox (en-US)" → "Dark Reader"
    private var name: String {
        if let item = extensions.installed(from: origin) { return item.name }
        for ending in [" - Chrome Web Store", " – Get this Extension"] {
            if let range = pageTitle.range(of: ending) { return String(pageTitle[..<range.lowerBound]) }
        }
        return "Extension"
    }

    private var detail: String? {
        switch market.activities[origin] {
        case .downloading: "Downloading…"
        case .installing: "Checking…"
        case .failed(let message): message
        case nil: extensions.installed(from: origin) == nil ? nil : "Find it under the puzzle button in the sidebar"
        }
    }
}

/// Ayarlar > Extensions'taki mağaza araması.
struct ExtensionSearchSection: View {
    @ViewState private var query = ""
    @ViewState private var results: [ExtensionListing] = []
    @ViewState private var isLoading = true
    @ViewState private var error: String?
    @ViewState private var attempt = 0

    private var text: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $query, prompt: Text("Search extensions"))
                    .labelsHidden()
                if isLoading { ProgressView().controlSize(.small) }
            }
            if let error {
                LabeledContent(error) {
                    Button("Try Again") { attempt += 1 }
                }
            } else if results.isEmpty, !isLoading {
                Text("No results for “\(text)”").foregroundStyle(.secondary)
            }
            ForEach(results) { ExtensionListingRow(listing: $0) }
        } header: {
            Text("Get Extensions")
        } footer: {
            Text("From Mozilla's add-on store. Without a search, you see extensions Mozilla has reviewed and recommends.")
                .settingsFooter()
        }
        .task(id: text + "#\(attempt)") {
            isLoading = true
            if !text.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            do {
                let found = try await ExtensionStore.shared.search(text)
                guard !Task.isCancelled else { return }
                results = found
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                self.error = ExtensionStore.message(for: error)
            }
            isLoading = false
        }
    }
}

private struct ExtensionListingRow: View {
    let listing: ExtensionListing
    @ObservedObject private var market = ExtensionStore.shared

    var body: some View {
        HStack(spacing: 12) {
            StoreIcon(url: listing.iconURL)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(listing.name).lineLimit(1)
                Text(listing.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if case .failed(let message) = market.activities[listing.origin] {
                    Text(message).font(.caption).foregroundStyle(.red)
                } else if listing.isLimited {
                    Label("Some features may not work in Mira", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("\(listing.author), \(listing.users.formatted(.number.notation(.compactName))) users")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ExtensionInstallButton(origin: listing.origin)
        }
        .animation(BrowserStore.snappy, value: market.activities[listing.origin])
    }
}

/// Mağaza simgesi: çerezsiz indirilir, bellekte tutulur.
private struct StoreIcon: View {
    let url: URL?
    @ViewState private var image: NSImage?
    private static let cache = NSCache<NSURL, NSImage>()
    private static let session = URLSession(configuration: .ephemeral)

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url, url.scheme == "https", url.host() == "addons.mozilla.org" else { return }
            if let cached = Self.cache.object(forKey: url as NSURL) { image = cached; return }
            guard let (data, _) = try? await Self.session.data(from: url), let loaded = NSImage(data: data) else { return }
            Self.cache.setObject(loaded, forKey: url as NSURL)
            image = loaded
        }
    }
}
