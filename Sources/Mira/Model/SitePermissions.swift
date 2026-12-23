import Foundation

/// Sitelerin isteyebileceği izinler.
enum MediaDevice: String, Codable, CaseIterable {
    case camera, microphone, location, screen
    /// Tıklama olmadan art arda indirme.
    case downloads

    /// Site için hatırlanabilen izinler. Ekran paylaşımı Chrome'daki gibi her seferinde sorulur.
    static let rememberable: [MediaDevice] = [.camera, .microphone, .location, .downloads]

    var name: String {
        switch self {
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .location: "Location"
        case .screen: "Screen sharing"
        case .downloads: "Automatic downloads"
        }
    }

    var icon: String {
        switch self {
        case .camera: "video.fill"
        case .microphone: "mic.fill"
        case .location: "location.fill"
        case .screen: "rectangle.on.rectangle"
        case .downloads: "arrow.down"
        }
    }

    var tint: (red: Double, green: Double, blue: Double) {
        switch self {
        case .camera: (0.0, 0.48, 1.0)
        case .microphone: (1.0, 0.58, 0.0)
        case .location: (0.2, 0.68, 0.33)
        case .screen: (0.55, 0.35, 0.95)
        case .downloads: (0.0, 0.6, 0.65)
        }
    }
}

/// Bir sitenin kamera, mikrofon ya da indirme isteği; kullanıcı karar verene kadar sayfanın üstünde kart olarak durur.
struct PermissionRequest: Identifiable, Equatable {
    let id = UUID()
    let host: String
    let devices: [MediaDevice]

    var summary: String {
        switch Set(devices) {
        case [.camera]: "wants to use your camera"
        case [.microphone]: "wants to use your microphone"
        case [.location]: "wants to know your location"
        case [.screen]: "wants to share your screen"
        case [.downloads]: "wants to download more files"
        default: "wants to use your camera and microphone"
        }
    }

    var title: String { host.isEmpty ? "This page" : host }

    /// Ekran paylaşımı ve adresi olmayan sayfalar hatırlanmaz.
    var canRemember: Bool { !host.isEmpty && !devices.contains(.screen) }
}

/// Site başına hatırlanan ayarlar (Chrome ve Arc'taki gibi): kamera/mikrofon kararları,
/// JavaScript ve reklam engelleyici istisnaları.
@MainActor
final class SitePermissions: ObservableObject {
    static let shared = SitePermissions()
    private static let key = "mira.sitePermissions"
    private static let javascriptKey = "mira.site.javascriptBlocked"
    private static let blockerKey = "mira.site.blockerAllowed"
    private static let popupsKey = "mira.site.popupsAllowed"

    /// site → cihaz → izin verildi mi
    @Published private(set) var decisions: [String: [String: Bool]]
    /// JavaScript'i kapatılmış siteler.
    @Published private(set) var javascriptBlocked: Set<String>
    /// Reklam engelleyicinin kapatıldığı siteler.
    @Published private(set) var blockerAllowed: Set<String>
    /// Tıklama olmadan da pencere açabilen siteler.
    @Published private(set) var popupsAllowed: Set<String>

    private init() {
        let defaults = UserDefaults.standard
        // Eski sürümler kararı "www."li ve "www."siz ayrı ayrı saklıyordu; tek anahtarda birleştirilir.
        var merged: [String: [String: Bool]] = [:]
        let stored = (defaults.dictionary(forKey: Self.key) as? [String: [String: Bool]]) ?? [:]
        for (host, entry) in stored.sorted(by: { $0.key.hasPrefix("www.") && !$1.key.hasPrefix("www.") }) {
            merged[Self.key(host), default: [:]].merge(entry) { _, new in new }
        }
        decisions = merged.filter { !$0.value.isEmpty }
        javascriptBlocked = Set(defaults.stringArray(forKey: Self.javascriptKey) ?? [])
        blockerAllowed = Set(defaults.stringArray(forKey: Self.blockerKey) ?? [])
        popupsAllowed = Set(defaults.stringArray(forKey: Self.popupsKey) ?? [])
    }

    /// Herhangi bir özel ayarı olan siteler.
    var hosts: [String] {
        Set(decisions.filter { !$0.value.isEmpty }.keys)
            .union(javascriptBlocked)
            .union(blockerAllowed)
            .union(popupsAllowed)
            .union(SiteZoom.hosts)
            .sorted()
    }

    func isJavaScriptEnabled(for host: String) -> Bool { !javascriptBlocked.contains(Self.key(host)) }
    func isBlockerEnabled(for host: String) -> Bool { !blockerAllowed.contains(Self.key(host)) }

    func setJavaScript(_ enabled: Bool, for host: String) {
        guard !host.isEmpty else { return }
        if enabled { javascriptBlocked.remove(Self.key(host)) } else { javascriptBlocked.insert(Self.key(host)) }
        UserDefaults.standard.set(Array(javascriptBlocked), forKey: Self.javascriptKey)
    }

    func setBlocker(_ enabled: Bool, for host: String) {
        guard !host.isEmpty else { return }
        if enabled { blockerAllowed.remove(Self.key(host)) } else { blockerAllowed.insert(Self.key(host)) }
        UserDefaults.standard.set(Array(blockerAllowed), forKey: Self.blockerKey)
    }

    func allowsPopups(for host: String) -> Bool { popupsAllowed.contains(Self.key(host)) }

    func setPopups(_ allowed: Bool, for host: String) {
        guard !host.isEmpty else { return }
        if allowed { popupsAllowed.insert(Self.key(host)) } else { popupsAllowed.remove(Self.key(host)) }
        UserDefaults.standard.set(Array(popupsAllowed), forKey: Self.popupsKey)
    }

    /// Cihaz için kayıtlı kararı siler; site bir dahaki sefere yeniden sorar.
    func clear(_ device: MediaDevice, for host: String) {
        guard var entry = decisions[Self.key(host)] else { return }
        entry.removeValue(forKey: device.rawValue)
        decisions[Self.key(host)] = entry.isEmpty ? nil : entry
        save()
    }

    /// "www." ayrımı yapılmaz: youtube.com ve www.youtube.com aynı site sayılır.
    static func key(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func state(of device: MediaDevice, for host: String) -> Bool? {
        decisions[Self.key(host)]?[device.rawValue]
    }

    /// Hepsi kayıtlıysa karar; biri bile engellendiyse engel; aksi halde kullanıcıya sorulur.
    func decision(for host: String, devices: [MediaDevice]) -> Bool? {
        let saved = devices.map { state(of: $0, for: host) }
        if saved.contains(false) { return false }
        if saved.allSatisfy({ $0 == true }) { return true }
        return nil
    }

    func set(_ allowed: Bool, for host: String, devices: [MediaDevice]) {
        guard !host.isEmpty else { return }
        var entry = decisions[Self.key(host)] ?? [:]
        for device in devices where MediaDevice.rememberable.contains(device) { entry[device.rawValue] = allowed }
        decisions[Self.key(host)] = entry.isEmpty ? nil : entry
        save()
    }

    /// Sitenin tüm özel ayarlarını varsayılana döndürür.
    func remove(host: String) {
        decisions.removeValue(forKey: Self.key(host))
        save()
        setJavaScript(true, for: host)
        setBlocker(true, for: host)
        setPopups(false, for: host)
        SiteZoom.set(1, for: host)
        objectWillChange.send()
    }

    func removeAll() {
        decisions = [:]
        save()
        javascriptBlocked = []
        blockerAllowed = []
        popupsAllowed = []
        UserDefaults.standard.removeObject(forKey: Self.javascriptKey)
        UserDefaults.standard.removeObject(forKey: Self.blockerKey)
        UserDefaults.standard.removeObject(forKey: Self.popupsKey)
        SiteZoom.removeAll()
        objectWillChange.send()
    }

    func savedState(of device: MediaDevice, for host: String) -> Bool? {
        state(of: device, for: host)
    }

    private func save() {
        UserDefaults.standard.set(decisions, forKey: Self.key)
        // Ayar hemen diske yazılır: uygulama beklenmedik kapansa da karar kaybolmaz.
        UserDefaults.standard.synchronize()
    }
}
