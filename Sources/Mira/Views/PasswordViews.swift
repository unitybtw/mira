import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Kaydetme önerisi

/// Bir siteye giriş yapınca sağ üstte çıkan "Save password?" kartı.
struct SavePasswordPrompt: View {
    @ObservedObject var tab: BrowserTab
    let pending: PendingPassword
    @ViewState private var reveals = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: "key.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlAccentColor)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(pending.isUpdate ? "Update password?" : "Save password?")
                        .font(.system(size: 13, weight: .semibold))
                    Text(pending.host)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.primary.opacity(0.07)))
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut(.cancelAction)
            }

            VStack(spacing: 0) {
                row(icon: "person.fill", text: pending.username.isEmpty ? "No username" : pending.username,
                    dimmed: pending.username.isEmpty)
                Divider().padding(.leading, 34)
                HStack(spacing: 0) {
                    row(icon: "lock.fill", text: reveals ? pending.password : String(repeating: "•", count: min(pending.password.count, 14)),
                        monospaced: reveals)
                    Button { reveals.toggle() } label: {
                        Image(systemName: reveals ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tooltip(reveals ? "Hide" : "Show")
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.05)))

            HStack(spacing: 8) {
                Menu {
                    Button("Never Save for This Site") {
                        PasswordVault.shared.addNeverSave(pending.host)
                        dismiss()
                    }
                    Button("Password Settings…") { PasswordAutofill.openSettings() }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .frame(width: 28)
                Spacer()
                GlassActionButton(title: "Not Now") { dismiss() }
                GlassActionButton(title: pending.isUpdate ? "Update" : "Save", prominent: true) {
                    let saved = PasswordVault.shared.save(host: pending.host, username: pending.username, password: pending.password)
                    dismiss()
                    if saved {
                        PasswordAutofill.shared.store?.showToast(pending.isUpdate ? "Password updated" : "Password saved", icon: "key.fill")
                    } else {
                        PasswordAutofill.shared.store?.showToast("Couldn't save password to vault", icon: "exclamationmark.triangle")
                    }
                }
            }
            Text("Passwords are stored encrypted on this Mac; Touch ID is required to fill them.")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 340)
        .glassBackground(cornerRadius: 20)
        .shadow(color: .black.opacity(0.22), radius: 26, y: 12)
        .task(id: pending.id) {
            // Yanıt verilmezse bir dakika sonra kendiliğinden kapanır.
            try? await Task.sleep(for: .seconds(60))
            if tab.pendingPassword?.id == pending.id { dismiss() }
        }
    }

    private func row(icon: String, text: String, dimmed: Bool = false, monospaced: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 12.5, design: monospaced ? .monospaced : .default))
                .foregroundStyle(dimmed ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { tab.pendingPassword = nil }
    }
}

// MARK: - Ayarlar › Şifreler

struct PasswordSettings: View {
    @ObservedObject private var vault = PasswordVault.shared
    @ViewState private var query = ""
    @ViewState private var revealed: Set<UUID> = []
    @ViewState private var pendingRemoval: Credential?
    @ViewState private var importedFile: URL?
    @ViewState private var importSummary: String?
    @ViewState private var isUnlocking = false

    private var filtered: [Credential] {
        let list = vault.credentials.sorted { $0.host.localizedStandardCompare($1.host) == .orderedAscending }
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return list }
        return list.filter { $0.host.localizedCaseInsensitiveContains(text) || $0.username.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        Group {
            if vault.isUnlocked {
                unlocked
                    .transition(.opacity)
            } else {
                locked
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.snappy(duration: 0.25), value: vault.isUnlocked)
        .task { await vault.loadInBackground() }
        .onChange(of: vault.isUnlocked) { if !vault.isUnlocked { revealed.removeAll() } }
        .alert("Delete the password for “\(pendingRemoval?.host ?? "")”?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Delete", role: .destructive) {
                if let credential = pendingRemoval { vault.remove(credential) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("This can't be undone. Your account on the site stays; only the entry in Mira is deleted.")
        }
    }

    // MARK: Kilitli

    private var locked: some View {
        ContentUnavailableView {
            Label(vault.loadError == nil ? "Passwords Are Locked" : "Passwords Unavailable", systemImage: "lock.fill")
        } description: {
            Text(vault.loadError ?? "Use Touch ID or your Mac's password to see them.")
        } actions: {
            if vault.loadError != nil {
                Button("Try Again") { Task { await vault.loadInBackground() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                Button {
                    isUnlocking = true
                    Task { @MainActor in
                        _ = await vault.unlock()
                        isUnlocking = false
                    }
                } label: {
                    Label("Unlock", systemImage: PasswordVault.biometryIcon)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isUnlocking)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: Açık

    private var unlocked: some View {
        Form {
            SettingsHeader(pane: .passwords)

            Section {
                Toggle("Offer to save passwords", isOn: $vault.offersToSave)
                LabeledContent {
                    Button("Lock Now") { vault.lock() }
                } label: {
                    Text("Unlocked")
                    Text("Locks after 3 minutes and when the display sleeps")
                }
            }

            Section("Saved Passwords") {
                if vault.credentials.count > 5 || !query.isEmpty {
                    TextField("Search", text: $query, prompt: Text("Search sites or usernames"))
                        .labelsHidden()
                }
                if filtered.isEmpty {
                    Text(vault.credentials.isEmpty ? "Mira offers to save a password when you sign in to a site." : "No results for “\(query)”")
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered) { credential in
                    CredentialRow(credential: credential, isRevealed: revealed.contains(credential.id)) {
                        if revealed.contains(credential.id) { revealed.remove(credential.id) } else { revealed.insert(credential.id) }
                    } onDelete: {
                        pendingRemoval = credential
                    }
                }
            }

            Section {
                LabeledContent {
                    HStack {
                        Button("Open Passwords") { openPasswordsApp() }
                        Button("Choose File…") { importCSV() }
                    }
                } label: {
                    Text("From a CSV file")
                    if let importSummary { Text(importSummary) }
                }
                if let importedFile {
                    LabeledContent {
                        Button("Move to Trash") {
                            NSWorkspace.shared.recycle([importedFile]) { _, _ in }
                            self.importedFile = nil
                        }
                    } label: {
                        Label("\(importedFile.lastPathComponent) still holds your passwords as plain text", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Import")
            } footer: {
                Text("In Apple's Passwords app, choose File › Export All Passwords. Files from Chrome, Safari, Firefox and 1Password work too.")
                    .settingsFooter()
            }

            if !vault.neverSave.isEmpty {
                Section("Never Saved") {
                    ForEach(vault.neverSave, id: \.self) { site in
                        LabeledContent(site) {
                            Button("Remove") { vault.removeNeverSave(site) }
                        }
                    }
                }
            }
        }
    }

    private func openPasswordsApp() {
        let candidates = ["/System/Applications/Passwords.app", "/Applications/Passwords.app"]
        if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a CSV file exported from Passwords, Safari, Chrome or Firefox"
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let result = vault.importCSV(text)
        withAnimation(.snappy) {
            if result.added + result.updated > 0 {
                importSummary = "\(result.added) new, \(result.updated) updated" + (result.skipped > 0 ? ", \(result.skipped) skipped" : "")
                importedFile = url
            } else {
                importSummary = "No passwords were imported — check the CSV format"
                importedFile = nil
            }
        }
    }
}

private struct CredentialRow: View {
    let credential: Credential
    let isRevealed: Bool
    let onToggleReveal: () -> Void
    let onDelete: () -> Void
    @ViewState private var isHovered = false
    @ViewState private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            if let url = URL(string: "https://\(credential.host)") {
                PanelIcon(url: url, name: credential.host, size: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(credential.host)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(credential.username.isEmpty ? "No username" : credential.username)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            .frame(minWidth: 140, alignment: .leading)
            Spacer(minLength: 8)
            Text(isRevealed ? credential.password : "••••••••")
                .font(.system(size: 12, design: isRevealed ? .monospaced : .default))
                .foregroundStyle(isRevealed ? .primary : .secondary)
                .lineLimit(1)
                .textSelection(.enabled)
                .contentTransition(.opacity)
            HStack(spacing: 2) {
                iconButton(isRevealed ? "eye.slash" : "eye", help: isRevealed ? "Hide" : "Show", action: onToggleReveal)
                iconButton(copied ? "checkmark" : "doc.on.doc", help: copied ? "Copied" : "Copy password") { copy(credential.password) }
                Menu {
                    Button("Copy Username") { copy(credential.username) }
                    Button("Open Site") {
                        if let url = URL(string: "https://\(credential.host)") { _ = PasswordAutofill.shared.store?.openTab(url: url) }
                    }
                    Divider()
                    Button("Delete…", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .frame(width: 26)
            }
            .opacity(isHovered || isRevealed ? 1 : 0.55)
        }
        .padding(.vertical, 2)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .animation(.snappy(duration: 0.2), value: isRevealed)
    }

    private func iconButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tooltip(help)
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Pano geçmişi tutan uygulamalar bu işareti görünce metni saklamaz.
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        // Kopyalanan şifre 90 saniye sonra panodan silinir (başka bir şey kopyalanmadıysa).
        let changeCount = pasteboard.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(90))
            if pasteboard.changeCount == changeCount { pasteboard.clearContents() }
        }
        // Ana penceredeki bildirim Ayarlar'ın arkasında kalır; onay düğmenin kendisinde gösterilir.
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
