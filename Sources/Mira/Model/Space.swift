import AppKit
import SwiftUI

/// Arc'taki "Space": kendi sabit sekmeleri, bugünkü sekmeleri ve renk teması olan çalışma alanı.
struct Space: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var icon: String
    var themeID: String
    /// Arc'taki profil gibi: çerezler ve girişler diğer alanlardan ayrı tutulur.
    var ownProfile: Bool?
    /// Arc'ın "Air Traffic Control"ü gibi: başka bir uygulamadan açılan bu sitelerin bağlantıları
    /// hangi alanda olursan ol bu alanda açılır ("github.com" alt alan adlarını da kapsar).
    var linkSites: [String]?

    var theme: SpaceTheme { SpaceTheme.named(themeID) }

    /// Bu alanın kurallarından adrese uyan en uzun (en belirli) site; uymazsa nil.
    func matchingSite(for url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return (linkSites ?? [])
            .filter { bare == $0 || bare.hasSuffix("." + $0) }
            .max { $0.count < $1.count }
    }

    /// Kullanıcının yazdığı "https://www.GitHub.com/foo" gibi bir metni "github.com"a indirger.
    static func normalizedSite(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: value.contains("://") ? value : "https://" + value), let host = url.host() { value = host }
        if value.hasPrefix("www.") { value.removeFirst(4) }
        guard value.contains("."), !value.contains(" "), !value.hasPrefix("."), !value.hasSuffix(".") else { return nil }
        return value
    }
    var isIsolated: Bool { ownProfile ?? false }

    static let icons = [
        "sparkles", "briefcase.fill", "house.fill", "book.fill",
        "paintpalette.fill", "gamecontroller.fill", "leaf.fill", "moon.stars.fill",
        "star.fill", "heart.fill", "bolt.fill", "flame.fill",
        "graduationcap.fill", "laptopcomputer", "chevron.left.forwardslash.chevron.right", "terminal.fill",
        "music.note", "film.fill", "camera.fill", "photo.fill",
        "cart.fill", "bag.fill", "creditcard.fill", "chart.bar.fill",
        "airplane", "globe.europe.africa.fill", "map.fill", "car.fill",
        "dumbbell.fill", "fork.knife", "cup.and.saucer.fill", "pawprint.fill",
        "person.2.fill", "bubble.left.and.bubble.right.fill", "newspaper.fill", "lightbulb.fill",
    ]

    /// Arc'taki gibi alan simgesi yerine emoji de seçilebilir.
    static let emojis = [
        "😀", "😎", "🤓", "🥳", "😴", "🤖",
        "💼", "🏠", "📚", "🎓", "💻", "🧠",
        "🎨", "🎮", "🎧", "🎬", "📷", "✍️",
        "🚀", "✈️", "🌍", "🏖️", "⚽️", "🏋️",
        "🍕", "☕️", "🛒", "💰", "📈", "🔥",
        "🌱", "🌙", "⭐️", "❤️", "🐶", "🦄",
    ]

    /// SF Symbol adı değilse simge bir emojidir.
    static func isEmoji(_ icon: String) -> Bool {
        !icon.isEmpty && NSImage(systemSymbolName: icon, accessibilityDescription: nil) == nil
    }
}

/// Arc'taki "Alan Oluştur" ekranının taslağı; oluşturulana kadar renkler canlı önizlenir.
struct SpaceDraft: Equatable {
    var name = ""
    var icon: String
    var themeID: String
    var ownProfile = false
}

struct SpaceTheme: Identifiable, Equatable {
    let id: String
    let name: String
    let colors: [Color]
    let isLight: Bool

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var accent: Color { colors[0] }
    var foreground: Color { isLight ? Color.black.opacity(0.82) : .white }
    var secondaryForeground: Color { foreground.opacity(isLight ? 0.5 : 0.62) }
    var selectedFill: Color { isLight ? .white.opacity(0.9) : .white.opacity(0.2) }
    var hoverFill: Color { isLight ? .black.opacity(0.05) : .white.opacity(0.08) }
    var tileFill: Color { isLight ? .black.opacity(0.04) : .white.opacity(0.08) }
    var fieldFill: Color { isLight ? .black.opacity(0.05) : .white.opacity(0.1) }

    static let all: [SpaceTheme] = [
        SpaceTheme(id: "lavender", name: "Lavender", colors: [Color(hex: 0x7479C9), Color(hex: 0x8A74BF)], isLight: false),
        SpaceTheme(id: "sunset", name: "Rose", colors: [Color(hex: 0xBE6F86), Color(hex: 0xC98872)], isLight: false),
        SpaceTheme(id: "ocean", name: "Ocean", colors: [Color(hex: 0x4F7FB5), Color(hex: 0x5596A8)], isLight: false),
        SpaceTheme(id: "forest", name: "Forest", colors: [Color(hex: 0x4E8470), Color(hex: 0x6C9473)], isLight: false),
        SpaceTheme(id: "midnight", name: "Midnight", colors: [Color(hex: 0x24252E), Color(hex: 0x30313C)], isLight: false),
        SpaceTheme(id: "mist", name: "Mist", colors: [Color(hex: 0xDDE2EE), Color(hex: 0xE5DEEC)], isLight: true),
        SpaceTheme(id: "sand", name: "Sand", colors: [Color(hex: 0xEDE6DC), Color(hex: 0xE6DACD)], isLight: true),
        SpaceTheme(id: "berry", name: "Berry", colors: [Color(hex: 0x9A5C9C), Color(hex: 0xB26690)], isLight: false),
        SpaceTheme(id: "amber", name: "Amber", colors: [Color(hex: 0xC48A4E), Color(hex: 0xC9A15C)], isLight: false),
        SpaceTheme(id: "sky", name: "Sky", colors: [Color(hex: 0xBFD9F2), Color(hex: 0xC9E4EC)], isLight: true),
        SpaceTheme(id: "blush", name: "Blush", colors: [Color(hex: 0xF2D6DC), Color(hex: 0xF0DDD2)], isLight: true),
    ]

    /// Arc gibi: her renk açık modda açık, koyu modda derin tonuyla gösterilir. Seçilen renk tanınır kalır:
    /// eskiden doygunluk 0,2'ye kırpıldığı için her renk aynı soluk griye dönüyordu. Siyaha yakın renkler
    /// (Midnight gibi) açık modda da koyu kalır.
    func adapted(to scheme: ColorScheme) -> SpaceTheme {
        let staysDark = scheme == .dark || isNearBlack
        let tones = colors.map { Self.tone(of: $0, dark: staysDark) }
        return SpaceTheme(id: id + (staysDark ? "~dark" : "~light"), name: name, colors: tones, isLight: !staysDark)
    }

    private var isNearBlack: Bool {
        guard let rgb = NSColor(colors[0]).usingColorSpace(.sRGB) else { return false }
        return rgb.brightnessComponent < 0.3
    }

    static func tone(of color: Color, dark: Bool) -> Color {
        let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let tone = dark
            ? NSColor(hue: hue, saturation: min(saturation * 0.8, 0.6), brightness: 0.24 + brightness * 0.14, alpha: 1)
            : NSColor(hue: hue, saturation: min(saturation * 0.5, 0.36), brightness: min(0.96, 0.85 + brightness * 0.1), alpha: 1)
        return Color(nsColor: tone)
    }

    static func named(_ id: String) -> SpaceTheme {
        if let custom = custom(id) { return custom }
        return all.first { $0.id == id } ?? all[0]
    }

    /// "custom:RRGGBB": kullanıcının seçtiği renkten iki tonlu bir degrade üretilir.
    static func customID(for color: Color) -> String {
        let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        let clamp = { (v: CGFloat) -> Int in Int((min(1, max(0, v)) * 255).rounded()) }
        let value = (clamp(rgb.redComponent) << 16) | (clamp(rgb.greenComponent) << 8) | clamp(rgb.blueComponent)
        return "custom:" + String(format: "%06X", value)
    }

    static func baseColor(of id: String) -> Color? {
        guard id.hasPrefix("custom:"), let hex = UInt32(id.dropFirst(7), radix: 16) else { return nil }
        return Color(hex: hex)
    }

    private static func custom(_ id: String) -> SpaceTheme? {
        guard let base = baseColor(of: id),
              let rgb = NSColor(base).usingColorSpace(.sRGB) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let second = NSColor(hue: (hue + 0.05).truncatingRemainder(dividingBy: 1),
                             saturation: saturation * 0.9, brightness: min(1, brightness * 1.06), alpha: 1)
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return SpaceTheme(id: id, name: "Custom", colors: [base, Color(nsColor: second)], isLight: luminance > 0.62)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
