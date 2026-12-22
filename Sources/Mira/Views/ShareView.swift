import SwiftUI
import AppKit
import CoreImage.CIFilterBuiltins

/// Chrome ve Edge'deki "Paylaş / QR kodu" paneli: sayfanın QR kodu, bağlantıyı kopyalama
/// ve macOS paylaşım hizmetleri (AirDrop, Mesajlar, Mail, Notlar…).
struct ShareView: View {
    let url: URL
    let title: String
    @EnvironmentObject private var store: BrowserStore
    @ViewState private var didCopy = false
    @ViewState private var didSaveQR = false
    @ViewState private var appeared = false

    private var services: [NSSharingService] {
        let preferred: [NSSharingService.Name] = [.sendViaAirDrop, .composeMessage, .composeEmail, .addToSafariReadingList]
        return preferred.compactMap { NSSharingService(named: $0) }.filter { $0.canPerform(withItems: [url]) }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                QRCodeImage(text: url.absoluteString)
                    .frame(width: 168, height: 168)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
                    .scaleEffect(appeared ? 1 : 0.86)
                    .opacity(appeared ? 1 : 0)
                VStack(spacing: 2) {
                    Text(title.isEmpty ? (url.host() ?? url.absoluteString) : title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(url.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url.absoluteString)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                Text("Scan with your phone's camera")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                GlassActionButton(title: didCopy ? "Copied" : "Copy",
                                  systemImage: didCopy ? "checkmark" : "link", prominent: true, fullWidth: true) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    withAnimation(.snappy) { didCopy = true }
                }
                .contentTransition(.interpolate)
                GlassActionButton(title: didSaveQR ? "Saved" : "Save QR Code",
                                  systemImage: didSaveQR ? "checkmark" : "square.and.arrow.down", fullWidth: true) {
                    if QRCodeImage.save(text: url.absoluteString, name: url.host() ?? "mira") {
                        withAnimation(.snappy) { didSaveQR = true }
                    }
                }
                .contentTransition(.interpolate)
            }

            if !services.isEmpty {
                Divider().opacity(0.6)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 10) {
                    ForEach(Array(services.enumerated()), id: \.offset) { index, service in
                        ServiceButton(service: service) { service.perform(withItems: [url]) }
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 6)
                            .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.05 + Double(index) * 0.03), value: appeared)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 300)
        .foregroundStyle(.primary)
        .environment(\.colorScheme, store.colorScheme)
        .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { appeared = true } }
    }
}

private struct ServiceButton: View {
    let service: NSSharingService
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(nsImage: service.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30, height: 30)
                Text(service.menuItemTitle.replacingOccurrences(of: "…", with: ""))
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(isHovering ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .tooltip(service.title)
        .onHover { isHovering = $0 }
    }
}

/// Keskin QR kodu: her modül piksel piksel büyütülür, bulanıklaşmaz.
struct QRCodeImage: View {
    let text: String
    private static let sharedContext = CIContext()
    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        if let image = Self.cachedRender(text, scale: 12) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .aspectRatio(1, contentMode: .fit)
        } else {
            Image(systemName: "qrcode").resizable().aspectRatio(1, contentMode: .fit).foregroundStyle(.black)
        }
    }

    private static func cachedRender(_ text: String, scale: CGFloat) -> NSImage? {
        let key = "\(scale)|\(text)" as NSString
        if let existing = cache.object(forKey: key) { return existing }
        guard let image = render(text, scale: scale) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func render(_ text: String, scale: CGFloat) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
        guard let cgImage = sharedContext.createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: output.extent.width, height: output.extent.height))
    }

    /// QR kodunu PNG olarak İndirilenler klasörüne kaydeder.
    @MainActor
    static func save(text: String, name: String) -> Bool {
        guard let image = render(text, scale: 20),
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
              let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return false }
        let safe = name.replacingOccurrences(of: "/", with: "-")
        var target = folder.appending(path: "QR – \(safe).png")
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path()) {
            target = folder.appending(path: "QR – \(safe) \(counter).png")
            counter += 1
        }
        do {
            try png.write(to: target)
            return true
        } catch {
            return false
        }
    }
}
