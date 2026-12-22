import AppKit
import CryptoKit
import LocalAuthentication
import Security
import SwiftUI

/// Kayıtlı bir giriş bilgisi.
struct Credential: Codable, Identifiable, Hashable {
    var id = UUID()
    var host: String
    var username: String
    var password: String
    var created = Date()
    var lastUsed: Date?
}

/// Mira'nın şifre kasası.
///
/// Şifreler `~/Library/Application Support/Mira/vault.bin` dosyasında AES-GCM ile şifreli durur;
/// anahtar macOS Anahtar Zinciri'ndedir. Bir şifreyi göstermek, kopyalamak ya da sayfaya doldurmak
/// Touch ID (ya da Mac parolası) ister; kilit birkaç dakika sonra ve ekran uyuyunca yeniden kapanır.
@MainActor
final class PasswordVault: ObservableObject {
    static let shared = PasswordVault()

    @Published private(set) var credentials: [Credential] = []
    @Published private(set) var neverSave: [String]
    /// Hangi sitede kaç kayıt olduğu (şifre içermez). Sayfa açılırken Anahtar Zinciri'ne
    /// gitmeden anahtar düğmesinin gösterilip gösterilmeyeceğine buradan karar verilir.
    @Published private(set) var siteCounts: [String: Int]
    @Published private(set) var isUnlocked = false
    /// Kasa okunamadıysa (anahtara erişim reddedildi vb.) hata metni.
    @Published private(set) var loadError: String?
    @Published var offersToSave: Bool {
        didSet { defaults.set(offersToSave, forKey: "mira.passwords.offer") }
    }

    private let defaults = UserDefaults.standard
    private var key: SymmetricKey?
    private var isLoaded = false
    private var lockTask: Task<Void, Never>?
    private static let unlockDuration: Duration = .seconds(180)
    private nonisolated static let keychainService = "Mira Password Vault"
    private nonisolated static let keychainAccount = "dev.mira.browser.vault"

    private static var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mira", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("vault.bin")
    }

    private init() {
        neverSave = defaults.stringArray(forKey: "mira.passwords.never") ?? []
        siteCounts = defaults.dictionary(forKey: "mira.passwords.index") as? [String: Int] ?? [:]
        offersToSave = defaults.object(forKey: "mira.passwords.offer") as? Bool ?? true
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PasswordVault.shared.lock() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PasswordVault.shared.lock() }
        }
    }

    // MARK: Yükleme ve kaydetme

    /// Kasa ilk gerektiğinde açılır; Mira başlarken Anahtar Zinciri'ne dokunulmaz.
    @discardableResult
    func loadIfNeeded() -> Bool {
        if isLoaded { return true }
        return open(with: Self.loadOrCreateKey())
    }

    private var isLoading = false

    /// Ayarlar için: anahtar arka planda okunur. Anahtar Zinciri izin sorarsa ana iş parçacığı beklemez, arayüz donmaz.
    func loadInBackground() async {
        guard !isLoaded, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let key = await Task.detached(priority: .userInitiated) { Self.loadOrCreateKey() }.value
        guard !isLoaded else { return }
        open(with: key)
    }

    @discardableResult
    private func open(with key: SymmetricKey?) -> Bool {
        guard let key else {
            loadError = "Couldn't access the vault key in the Keychain."
            return false
        }
        self.key = key
        if FileManager.default.fileExists(atPath: Self.fileURL.path) {
            do {
                let data = try Data(contentsOf: Self.fileURL)
                let box = try AES.GCM.SealedBox(combined: data)
                let plain = try AES.GCM.open(box, using: key)
                credentials = try JSONDecoder().decode([Credential].self, from: plain)
                isLoaded = true
                loadError = nil
                updateIndex()
                return true
            } catch {
                // Dosya bozuk, okunamıyor ya da anahtar değişmiş: üzerine yazmamak için kasayı yüklenmemiş sayarız.
                loadError = "Couldn't open the password vault."
                self.key = nil
                return false
            }
        }
        isLoaded = true
        loadError = nil
        return true
    }

    private func save() {
        guard isLoaded, let key, let data = try? JSONEncoder().encode(credentials),
              let sealed = try? AES.GCM.seal(data, using: key).combined else { return }
        try? sealed.write(to: Self.fileURL, options: [.atomic, .completeFileProtection])
        updateIndex()
    }

    private func updateIndex() {
        siteCounts = Dictionary(credentials.map { (Self.site(of: $0.host), 1) }, uniquingKeysWith: +)
        defaults.set(siteCounts, forKey: "mira.passwords.index")
    }

    /// Anahtar Zinciri'ne dokunmadan: bu sitede kayıtlı hesap sayısı.
    func savedCount(for host: String) -> Int { siteCounts[Self.site(of: host)] ?? 0 }

    private nonisolated static func loadOrCreateKey() -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { return nil }

        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrLabel as String: keychainService,
            kSecAttrDescription as String: "Key that encrypts the Mira browser's saved passwords",
            kSecValueData as String: data,
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess ? key : nil
    }

    // MARK: Touch ID

    /// Touch ID ya da Mac parolası ister; kısa bir süre açık kalır.
    func unlock(reason: String = "show your saved passwords") async -> Bool {
        if isUnlocked { scheduleLock(); return true }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard success else { return false }
            withAnimation(.snappy) { isUnlocked = true }
            scheduleLock()
            return true
        } catch {
            return false
        }
    }

    func lock() {
        lockTask?.cancel()
        guard isUnlocked else { return }
        withAnimation(.snappy) { isUnlocked = false }
    }

    private func scheduleLock() {
        lockTask?.cancel()
        lockTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.unlockDuration)
            guard !Task.isCancelled else { return }
            self?.lock()
        }
    }

    /// Bu Mac'te Touch ID var mı (düğmelerde doğru simgeyi göstermek için).
    static var biometryIcon: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return context.biometryType == .touchID ? "touchid" : "lock.open.fill"
    }

    // MARK: Sorgular

    /// Alan adının kayıt edilebilir kısmı: "accounts.google.com" → "google.com", "www.hepsiburada.com.tr" → "hepsiburada.com.tr".
    /// IP adresleri ve çok kiracılı barındırma uzantıları (github.io, vercel.app…) çapraz eşleşmemesi için bölünmeden korunur.
    static func site(of host: String) -> String {
        let normalized = normalize(host)
        if normalized.contains(":") { return normalized }
        let labels = normalized.split(separator: ".")
        if labels.count == 4, labels.allSatisfy({ UInt8($0) != nil }) { return normalized }
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        let suffix2 = labels.suffix(2).joined(separator: ".")
        let multiTenant: Set<String> = [
            "github.io", "gitlab.io", "vercel.app", "netlify.app", "pages.dev",
            "herokuapp.com", "appspot.com", "web.app", "firebaseapp.com", "onrender.com",
            "fly.dev", "railway.app", "workers.dev", "azurewebsites.net", "cloudfront.net",
            "amazonaws.com", "blogspot.com", "wordpress.com", "tumblr.com", "notion.site",
        ]
        if multiTenant.contains(suffix2) {
            return labels.suffix(3).joined(separator: ".")
        }
        let secondLevel: Set<String> = ["com", "co", "org", "net", "gov", "edu", "ac", "gen", "bel", "web", "av", "biz", "info", "k12", "ltd", "plc"]
        let count = secondLevel.contains(String(labels[labels.count - 2])) ? 3 : 2
        return labels.suffix(count).joined(separator: ".")
    }

    static func normalize(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Sayfaya uyan hesaplar; tam aynı alan adı önce, sonra en son kullanılan.
    func matches(for host: String) -> [Credential] {
        guard loadIfNeeded() else { return [] }
        let host = Self.normalize(host)
        let site = Self.site(of: host)
        return credentials
            .filter { Self.site(of: $0.host) == site }
            .sorted { lhs, rhs in
                let left = lhs.host == host, right = rhs.host == host
                if left != right { return left }
                return (lhs.lastUsed ?? lhs.created) > (rhs.lastUsed ?? rhs.created)
            }
    }

    func isNeverSaved(_ host: String) -> Bool { neverSave.contains(Self.site(of: host)) }

    // MARK: Değişiklikler

    enum SaveKind { case new, update, same }

    func kind(host: String, username: String, password: String) -> SaveKind {
        guard let existing = matches(for: host).first(where: { $0.username == username && Self.site(of: $0.host) == Self.site(of: host) }) else {
            return .new
        }
        return existing.password == password ? .same : .update
    }

    @discardableResult
    func save(host: String, username: String, password: String) -> Bool {
        guard loadIfNeeded() else { return false }
        let host = Self.normalize(host)
        if let index = credentials.firstIndex(where: { Self.site(of: $0.host) == Self.site(of: host) && $0.username == username }) {
            credentials[index].password = password
            credentials[index].host = host
            credentials[index].lastUsed = Date()
        } else {
            credentials.append(Credential(host: host, username: username, password: password))
        }
        save()
        return true
    }

    func markUsed(_ credential: Credential) {
        guard let index = credentials.firstIndex(where: { $0.id == credential.id }) else { return }
        credentials[index].lastUsed = Date()
        save()
    }

    func update(_ credential: Credential) {
        guard let index = credentials.firstIndex(where: { $0.id == credential.id }) else { return }
        credentials[index] = credential
        save()
    }

    func remove(_ credential: Credential) {
        credentials.removeAll { $0.id == credential.id }
        save()
    }

    func addNeverSave(_ host: String) {
        let site = Self.site(of: host)
        guard !neverSave.contains(site) else { return }
        neverSave.append(site)
        defaults.set(neverSave, forKey: "mira.passwords.never")
    }

    func removeNeverSave(_ site: String) {
        neverSave.removeAll { $0 == site }
        defaults.set(neverSave, forKey: "mira.passwords.never")
    }

    // MARK: İçe aktarma

    /// Apple Passwords (Title,URL,Username,Password,Notes,OTPAuth), Safari, Chrome, Firefox ve 1Password CSV dışa aktarımları.
    /// Döndürdüğü değer: (eklenen, güncellenen, atlanan).
    func importCSV(_ text: String) -> (added: Int, updated: Int, skipped: Int) {
        guard loadIfNeeded() else { return (0, 0, 0) }
        let rows = Self.parseCSV(text)
        guard let header = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }) else { return (0, 0, 0) }
        func column(_ names: [String]) -> Int? { header.firstIndex { names.contains($0) } }
        guard let urlColumn = column(["url", "website", "login_uri", "web site", "adres"]),
              let passwordColumn = column(["password", "login_password", "parola", "password"]) else { return (0, 0, rows.count) }
        let userColumn = column(["username", "login", "login_username", "user name", "email", "username"])

        var added = 0, updated = 0, skipped = 0
        for row in rows.dropFirst() {
            guard row.count > max(urlColumn, passwordColumn) else { skipped += 1; continue }
            let rawURL = row[urlColumn].trimmingCharacters(in: .whitespaces)
            let password = row[passwordColumn]
            let username = userColumn.flatMap { row.count > $0 ? row[$0] : nil } ?? ""
            let url = URL(string: rawURL.contains("://") ? rawURL : "https://" + rawURL)
            guard let host = url?.host(), !host.isEmpty, !password.isEmpty else { skipped += 1; continue }
            switch kind(host: host, username: username, password: password) {
            case .new: added += 1
            case .update: updated += 1
            case .same: skipped += 1; continue
            }
            let normalized = Self.normalize(host)
            if let index = credentials.firstIndex(where: { Self.site(of: $0.host) == Self.site(of: normalized) && $0.username == username }) {
                credentials[index].password = password
            } else {
                credentials.append(Credential(host: normalized, username: username, password: password))
            }
        }
        save()
        return (added, updated, skipped)
    }

    /// Tırnaklı alanları, alan içindeki virgül ve satır sonlarını doğru okuyan küçük CSV ayrıştırıcı.
    static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character?
        while let char = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else { inQuotes = false }
                } else {
                    field.append(char)
                }
            } else {
                switch char {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n", "\r":
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                default: field.append(char)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    // MARK: Güçlü şifre

    /// Apple'ın önerdiği biçimde güçlü şifre: "kudVaq-4wexho-zyhqyc" (büyük harf ve rakam içerir).
    static func generatePassword() -> String {
        let letters = Array("abcdefghijkmnopqrstuvwxyz")
        let digits = Array("23456789")
        var groups = (0..<3).map { _ in String((0..<6).map { _ in letters.randomElement()! }) }
        // Rastgele bir gruba bir büyük harf, başka bir konuma bir rakam koy.
        var all = Array(groups.joined(separator: "-"))
        let positions = all.indices.filter { all[$0] != "-" }.shuffled()
        all[positions[0]] = Character(all[positions[0]].uppercased())
        all[positions[1]] = digits.randomElement()!
        groups = String(all).split(separator: "-").map(String.init)
        return groups.joined(separator: "-")
    }
}
