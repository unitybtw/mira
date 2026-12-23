import SwiftUI

/// Arc tarzı izin kartı: site adı, istenen cihazlar, "Block" ve "Allow".
struct PermissionPrompt: View {
    @ObservedObject var tab: BrowserTab
    let request: PermissionRequest
    @ViewState private var remember = true
    /// Kart yeni çıktı: sayfaya yapılan bir çift tıklama ya da önceki kartın düğmesi izin vermiş sayılmasın.
    @ViewState private var isReady = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HStack(spacing: -6) {
                ForEach(request.devices, id: \.self) { device in
                    Image(systemName: device.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color(red: device.tint.red, green: device.tint.green, blue: device.tint.blue)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(request.title)
                    .font(.system(size: 13, weight: .semibold))
                    // Uzun adın sonu görünür: siteyi belirleyen kısım orasıdır.
                    .lineLimit(2)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
                Text(request.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                if request.canRemember {
                    Toggle("Remember for this site", isOn: $remember)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }

                HStack(spacing: 8) {
                    Spacer()
                    GlassActionButton(title: "Block") {
                        tab.resolvePermission(false, remember: remember)
                    }
                    GlassActionButton(title: "Allow", prominent: true) {
                        tab.resolvePermission(true, remember: remember)
                    }
                    .disabled(!isReady)
                }
                .padding(.top, 8)
            }
        }
        .padding(14)
        .frame(width: 380)
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.15)) { isReady = true }
        }
        .glassBackground(cornerRadius: 18)
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
    }
}
