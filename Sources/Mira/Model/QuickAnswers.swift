import Foundation

/// Chrome'daki site arama kısayolları: "yt kedi videoları" doğrudan YouTube'da arar.
enum SiteShortcuts {
    struct Shortcut {
        let keyword: String
        let site: String
        let name: String
    }

    static let all: [Shortcut] = [
        Shortcut(keyword: "yt", site: "youtube", name: "YouTube"),
        Shortcut(keyword: "w", site: "wikipedia", name: "Wikipedia"),
        Shortcut(keyword: "wiki", site: "wikipedia", name: "Wikipedia"),
        Shortcut(keyword: "gh", site: "github", name: "GitHub"),
        Shortcut(keyword: "so", site: "stackoverflow", name: "Stack Overflow"),
        Shortcut(keyword: "r", site: "reddit", name: "Reddit"),
        Shortcut(keyword: "x", site: "x", name: "X"),
        Shortcut(keyword: "map", site: "google_maps", name: "Google Maps"),
        Shortcut(keyword: "maps", site: "google_maps", name: "Google Maps"),
        Shortcut(keyword: "news", site: "news", name: "Google News"),
        Shortcut(keyword: "amz", site: "amazon", name: "Amazon"),
        Shortcut(keyword: "ty", site: "trendyol", name: "Trendyol"),
        Shortcut(keyword: "hb", site: "hepsiburada", name: "Hepsiburada"),
        Shortcut(keyword: "imdb", site: "imdb", name: "IMDb"),
        Shortcut(keyword: "eksi", site: "eksisozluk", name: "Ekşi Sözlük"),
        Shortcut(keyword: "sp", site: "spotify", name: "Spotify"),
        Shortcut(keyword: "hn", site: "hackernews", name: "Hacker News"),
    ]

    /// "yt kedi" → (YouTube, "kedi"). Yalnızca anahtar kelime yazıldıysa sorgu boştur.
    static func match(_ text: String) -> (Shortcut, String)? {
        let parts = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first, let shortcut = all.first(where: { $0.keyword == first.lowercased() }) else { return nil }
        let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        // "x" ya da "r" tek başına yazılınca kısayol değil, normal arama sayılır.
        if rest.isEmpty && shortcut.keyword.count < 2 { return nil }
        return (shortcut, rest)
    }

    @MainActor
    static func url(for shortcut: Shortcut, query: String) -> URL {
        let language = PageTranslator.defaultTarget.languageCode?.identifier ?? "en"
        return AgentSites.url(site: shortcut.site, query: query, language: language).0
    }
}

/// Chrome ve Arc'taki gibi komut çubuğunda hesap: "12*(3+4)", "2^10", "%18 of 250", "sqrt 2".
enum QuickCalculator {
    /// Metin bir hesap gibi görünüyorsa sonucunu döndürür.
    static func evaluate(_ text: String) -> Double? {
        var expression = text.trimmingCharacters(in: .whitespaces)
        if expression.hasPrefix("=") { expression.removeFirst() }
        expression = expression.lowercased()
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")
            .replacingOccurrences(of: "kök", with: "sqrt")
        // "%18 of 250" / "250'nin %18'i"
        if let percent = percentOf(expression) { return percent }
        // Tarih ("2024-12-18") ya da telefon numarası gibi görünen metin hesap sayılmaz.
        if expression.range(of: #"^\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}$|^\+?\d[\d -]{7,}$"#, options: .regularExpression) != nil { return nil }
        // Virgül binlik ayırıcıdır: "1,250 * 3" → 1250 * 3.
        expression = expression.replacingOccurrences(of: ",", with: "")
        // En az bir işlem ya da fonksiyon olmalı; tek sayı hesap sayılmaz.
        let hasOperator = expression.dropFirst().contains { "+-*/^%".contains($0) }
            || ["sqrt", "sin", "cos", "tan", "log", "ln", "pi"].contains { expression.contains($0) }
        guard hasOperator, expression.allSatisfy({ "0123456789.+-*/^%() sqrtincoaglpe".contains($0) }) else { return nil }
        var parser = Parser(Array(expression.filter { $0 != " " }))
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    static func format(_ value: Double) -> String {
        let formatter = displayFormatter
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = abs(value) < 1 ? 10 : 6
        formatter.usesGroupingSeparator = abs(value) >= 10_000
        if abs(value) >= 1e15 || (abs(value) < 1e-9 && value != 0) {
            formatter.numberStyle = .scientific
            formatter.maximumFractionDigits = 6
        }
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Biçimlendirici bir kez kurulur (her çağrıda yeni NumberFormatter oluşturmak pahalıdır); yalnızca ana iş parçacığında kullanılır.
    private static let displayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    /// Panoya kopyalanacak sade biçim (binlik ayırıcı yok, ondalık nokta).
    static func plain(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.maximumFractionDigits = 10
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static let percentRegexes: [NSRegularExpression] = [
        #"^%\s*([\d.,]+)\s*(?:of|nin|nın|nun|nün)?\s*([\d.,]+)$"#,
        #"^([\d.,]+)\s*%\s*(?:of)\s*([\d.,]+)$"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    private static func percentOf(_ text: String) -> Double? {
        for regex in percentRegexes {
            guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text),
                  let percent = Double(text[a].replacingOccurrences(of: ",", with: ".")),
                  let base = Double(text[b].replacingOccurrences(of: ",", with: ".")) else { continue }
            return base * percent / 100
        }
        return nil
    }

    /// Öncelik sırasıyla: toplama/çıkarma, çarpma/bölme/mod, üs (sağdan), tekli eksi, fonksiyonlar ve parantez.
    private struct Parser {
        let chars: [Character]
        var index = 0
        init(_ chars: [Character]) { self.chars = chars }

        var isAtEnd: Bool { index >= chars.count }
        private var current: Character? { index < chars.count ? chars[index] : nil }

        mutating func parseExpression() -> Double? {
            guard var value = parseTerm() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                value = op == "+" ? value + rhs : value - rhs
            }
            return value
        }

        mutating func parseTerm() -> Double? {
            guard var value = parsePower() else { return nil }
            while let op = current, op == "*" || op == "/" || op == "%" {
                index += 1
                // "50%" tek başına: yüzde.
                if op == "%", current == nil || current == ")" || current == "+" || current == "-" {
                    value /= 100
                    continue
                }
                guard let rhs = parsePower() else { return nil }
                switch op {
                case "*": value *= rhs
                case "/": value /= rhs
                default: value = value.truncatingRemainder(dividingBy: rhs)
                }
            }
            return value
        }

        mutating func parsePower() -> Double? {
            guard let base = parseUnary() else { return nil }
            if current == "^" {
                index += 1
                guard let exponent = parsePower() else { return nil }
                return pow(base, exponent)
            }
            return base
        }

        mutating func parseUnary() -> Double? {
            if current == "-" { index += 1; return parseUnary().map { -$0 } }
            if current == "+" { index += 1; return parseUnary() }
            return parsePrimary()
        }

        mutating func parsePrimary() -> Double? {
            if current == "(" {
                index += 1
                let value = parseExpression()
                guard current == ")" else { return nil }
                index += 1
                return value
            }
            for (name, function) in Self.functions where matches(name) {
                index += name.count
                if name == "pi" { return Double.pi }
                if name == "e" { return M_E }
                guard let argument = parseUnary() else { return nil }
                return function(argument)
            }
            var digits = ""
            while let c = current, c.isNumber || c == "." { digits.append(c); index += 1 }
            return Double(digits)
        }

        private func matches(_ name: String) -> Bool {
            let end = index + name.count
            guard end <= chars.count else { return false }
            return String(chars[index..<end]) == name
        }

        private static let functions: [(String, (Double) -> Double)] = [
            ("sqrt", { sqrt($0) }), ("sin", { sin($0) }), ("cos", { cos($0) }), ("tan", { tan($0) }),
            ("log", { log10($0) }), ("ln", { log($0) }), ("pi", { _ in .pi }), ("e", { _ in M_E }),
        ]
    }
}

// MARK: - Birim dönüştürme

/// Komut çubuğunda "5 km mil", "100 f c", "2,5 kg to lb", "1 gb kaç mb" gibi dönüştürmeler (Chrome/Arc adres çubuğu gibi).
/// Ağ kullanılmaz; para birimleri bilerek yok (güncel kur ister).
enum UnitConverter {
    struct Result {
        let value: Double
        let unit: String
        let source: String
        var text: String { "\(QuickCalculator.format(value)) \(unit)" }
    }

    private enum Dimension { case length, mass, volume, area, speed, data, time, temperature }

    private struct Unit {
        let symbol: String
        let dimension: Dimension
        let factor: Double      // ana birime çarpan (sıcaklıkta kullanılmaz)
        let aliases: [String]
    }

    private static let units: [Unit] = [
        Unit(symbol: "mm", dimension: .length, factor: 0.001, aliases: ["mm", "milimetre", "millimeter"]),
        Unit(symbol: "cm", dimension: .length, factor: 0.01, aliases: ["cm", "santim", "santimetre", "centimeter"]),
        Unit(symbol: "m", dimension: .length, factor: 1, aliases: ["m", "metre", "meter", "metres", "meters"]),
        Unit(symbol: "km", dimension: .length, factor: 1000, aliases: ["km", "kilometre", "kilometer"]),
        Unit(symbol: "in", dimension: .length, factor: 0.0254, aliases: ["in", "inç", "inch", "inches", "\""]),
        Unit(symbol: "ft", dimension: .length, factor: 0.3048, aliases: ["ft", "feet", "foot", "fit"]),
        Unit(symbol: "yd", dimension: .length, factor: 0.9144, aliases: ["yd", "yard", "yarda"]),
        Unit(symbol: "mi", dimension: .length, factor: 1609.344, aliases: ["mi", "mil", "mile", "miles"]),
        Unit(symbol: "nmi", dimension: .length, factor: 1852, aliases: ["nmi", "denizmili"]),

        Unit(symbol: "mg", dimension: .mass, factor: 0.000001, aliases: ["mg", "miligram"]),
        Unit(symbol: "g", dimension: .mass, factor: 0.001, aliases: ["g", "gr", "gram"]),
        Unit(symbol: "kg", dimension: .mass, factor: 1, aliases: ["kg", "kilo", "kilogram"]),
        Unit(symbol: "t", dimension: .mass, factor: 1000, aliases: ["t", "ton"]),
        Unit(symbol: "oz", dimension: .mass, factor: 0.028349523125, aliases: ["oz", "ons", "ounce"]),
        Unit(symbol: "lb", dimension: .mass, factor: 0.45359237, aliases: ["lb", "lbs", "pound", "libre"]),

        Unit(symbol: "ml", dimension: .volume, factor: 0.001, aliases: ["ml", "mililitre", "milliliter"]),
        Unit(symbol: "L", dimension: .volume, factor: 1, aliases: ["l", "lt", "litre", "liter"]),
        Unit(symbol: "gal", dimension: .volume, factor: 3.785411784, aliases: ["gal", "galon", "gallon"]),
        Unit(symbol: "cups", dimension: .volume, factor: 0.24, aliases: ["cup", "bardak", "su bardağı"]),
        Unit(symbol: "fl oz", dimension: .volume, factor: 0.0295735295625, aliases: ["floz", "fl oz"]),

        Unit(symbol: "m²", dimension: .area, factor: 1, aliases: ["m2", "m²", "metrekare"]),
        Unit(symbol: "km²", dimension: .area, factor: 1_000_000, aliases: ["km2", "km²", "kilometrekare"]),
        Unit(symbol: "dönüm", dimension: .area, factor: 1000, aliases: ["dönüm", "donum"]),
        Unit(symbol: "ha", dimension: .area, factor: 10_000, aliases: ["ha", "hektar", "hectare"]),
        Unit(symbol: "ft²", dimension: .area, factor: 0.09290304, aliases: ["ft2", "ft²", "sqft"]),
        Unit(symbol: "acres", dimension: .area, factor: 4046.8564224, aliases: ["acre", "akre", "acres"]),

        Unit(symbol: "km/h", dimension: .speed, factor: 1 / 3.6, aliases: ["km/h", "kmh", "km/sa", "kph"]),
        Unit(symbol: "m/s", dimension: .speed, factor: 1, aliases: ["m/s", "mps"]),
        Unit(symbol: "mph", dimension: .speed, factor: 0.44704, aliases: ["mph"]),
        Unit(symbol: "kn", dimension: .speed, factor: 0.514444, aliases: ["knot", "kn", "knots", "deniz mili/sa"]),

        Unit(symbol: "B", dimension: .data, factor: 1, aliases: ["b", "byte", "bayt"]),
        Unit(symbol: "KB", dimension: .data, factor: 1e3, aliases: ["kb", "kilobayt", "kilobyte"]),
        Unit(symbol: "MB", dimension: .data, factor: 1e6, aliases: ["mb", "megabayt", "megabyte"]),
        Unit(symbol: "GB", dimension: .data, factor: 1e9, aliases: ["gb", "gigabayt", "gigabyte"]),
        Unit(symbol: "TB", dimension: .data, factor: 1e12, aliases: ["tb", "terabayt", "terabyte"]),
        Unit(symbol: "GiB", dimension: .data, factor: 1_073_741_824, aliases: ["gib"]),
        Unit(symbol: "MiB", dimension: .data, factor: 1_048_576, aliases: ["mib"]),

        Unit(symbol: "s", dimension: .time, factor: 1, aliases: ["s", "sn", "saniye", "sec", "second", "seconds"]),
        Unit(symbol: "min", dimension: .time, factor: 60, aliases: ["dk", "dakika", "min", "minute", "minutes"]),
        Unit(symbol: "h", dimension: .time, factor: 3600, aliases: ["sa", "saat", "h", "hour", "hours"]),
        Unit(symbol: "days", dimension: .time, factor: 86400, aliases: ["gün", "gun", "day", "days"]),
        Unit(symbol: "weeks", dimension: .time, factor: 604_800, aliases: ["hafta", "week", "weeks"]),
        Unit(symbol: "years", dimension: .time, factor: 31_557_600, aliases: ["yıl", "yil", "year", "years"]),

        Unit(symbol: "°C", dimension: .temperature, factor: 1, aliases: ["c", "°c", "celsius", "santigrat", "derece"]),
        Unit(symbol: "°F", dimension: .temperature, factor: 1, aliases: ["f", "°f", "fahrenheit"]),
        Unit(symbol: "K", dimension: .temperature, factor: 1, aliases: ["k", "kelvin"]),
    ]

    private static func unit(named raw: String) -> Unit? {
        let name = raw.lowercased().trimmingCharacters(in: .whitespaces)
        return units.first { $0.aliases.contains(name) }
    }

    private static let conversionRegex = try? NSRegularExpression(
        pattern: #"^\s*(-?[0-9]+(?:[.,][0-9]+)?)\s*([^\s0-9].*?)\s+(?:(?:to|in|into|=|->|→|kaç|kac|ise)\s+)?([^\s0-9].*?)\s*(?:eder|yapar|\?)?\s*$"#,
        options: [.caseInsensitive])

    /// "5 km mil", "5km to mi", "100 f in c", "1 gb kaç mb", "72°f c".
    static func convert(_ text: String) -> Result? {
        // Hızlı ön eleme: rakamla başlamayan metinler için düzenli ifade hiç çalıştırılmaz.
        guard let first = text.trimmingCharacters(in: .whitespaces).first, first.isNumber || first == "-",
              let regex = conversionRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let fromRange = Range(match.range(at: 2), in: text),
              let toRange = Range(match.range(at: 3), in: text),
              let number = Double(text[numberRange].replacingOccurrences(of: ",", with: ".")),
              let from = unit(named: String(text[fromRange])),
              let to = unit(named: String(text[toRange])),
              from.dimension == to.dimension, from.symbol != to.symbol
        else { return nil }

        let value: Double
        if from.dimension == .temperature {
            let celsius: Double = switch from.symbol {
            case "°F": (number - 32) * 5 / 9
            case "K": number - 273.15
            default: number
            }
            value = switch to.symbol {
            case "°F": celsius * 9 / 5 + 32
            case "K": celsius + 273.15
            default: celsius
            }
        } else {
            value = number * from.factor / to.factor
        }
        return Result(value: value, unit: to.symbol, source: "\(QuickCalculator.format(number)) \(from.symbol)")
    }
}

// MARK: - Dünya saati

/// "saat tokyo", "tokyo saat kaç", "new york saati": şehrin yerel saati.
enum WorldClock {
    private static let cities: [(names: [String], title: String, zone: String)] = [
        (["istanbul", "türkiye", "turkey", "ankara", "izmir"], "Istanbul", "Europe/Istanbul"),
        (["londra", "london", "ingiltere", "uk", "england"], "London", "Europe/London"),
        (["paris", "fransa", "france"], "Paris", "Europe/Paris"),
        (["berlin", "almanya", "germany"], "Berlin", "Europe/Berlin"),
        (["amsterdam", "hollanda"], "Amsterdam", "Europe/Amsterdam"),
        (["roma", "rome", "italya"], "Rome", "Europe/Rome"),
        (["madrid", "ispanya"], "Madrid", "Europe/Madrid"),
        (["moskova", "moscow", "rusya"], "Moscow", "Europe/Moscow"),
        (["dubai", "bae"], "Dubai", "Asia/Dubai"),
        (["bakü", "baku", "azerbaycan"], "Baku", "Asia/Baku"),
        (["tahran", "iran"], "Tehran", "Asia/Tehran"),
        (["delhi", "hindistan", "mumbai"], "New Delhi", "Asia/Kolkata"),
        (["pekin", "beijing", "çin", "şanghay", "shanghai"], "Beijing", "Asia/Shanghai"),
        (["tokyo", "japonya", "japan"], "Tokyo", "Asia/Tokyo"),
        (["seul", "seoul", "kore"], "Seoul", "Asia/Seoul"),
        (["singapur", "singapore"], "Singapore", "Asia/Singapore"),
        (["sidney", "sydney", "avustralya", "australia"], "Sydney", "Australia/Sydney"),
        (["new york", "newyork", "ny", "nyc"], "New York", "America/New_York"),
        (["los angeles", "la", "san francisco", "kaliforniya"], "Los Angeles", "America/Los_Angeles"),
        (["chicago"], "Chicago", "America/Chicago"),
        (["toronto", "kanada"], "Toronto", "America/Toronto"),
        (["sao paulo", "brezilya"], "São Paulo", "America/Sao_Paulo"),
        (["meksiko", "mexico city", "meksika"], "Mexico City", "America/Mexico_City"),
        (["kahire", "cairo", "mısır"], "Cairo", "Africa/Cairo"),
        (["utc", "gmt"], "UTC", "UTC"),
    ]

    struct Result { let city: String; let time: String; let detail: String }

    static func lookup(_ text: String) -> Result? {
        var query = text.lowercased(with: Locale(identifier: "en_US")).trimmingCharacters(in: .whitespaces)
        let markers = ["what time is it in", "what's the time in", "whats the time in", "current time in",
                       "saat kaç", "saat kac", "saati", "saat", "time in", "time"]
        guard markers.contains(where: { query.contains($0) }) else { return nil }
        for marker in markers { query = query.replacingOccurrences(of: marker, with: " ") }
        query = query.replacingOccurrences(of: "?", with: "").trimmingCharacters(in: .whitespaces)
        for suffix in ["'da", "'de", "'ta", "'te"] where query.hasSuffix(suffix) { query.removeLast(suffix.count) }
        guard !query.isEmpty,
              let city = cities.first(where: { $0.names.contains(query) }),
              let zone = TimeZone(identifier: city.zone) else { return nil }

        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = zone
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: now)
        formatter.dateFormat = "EEEE, MMMM d"
        let day = formatter.string(from: now)

        let difference = (zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 60
        let offset: String
        if difference == 0 {
            offset = "same as your time"
        } else {
            let hours = Double(abs(difference)) / 60
            let amount = hours == hours.rounded() ? String(Int(hours)) : String(format: "%.1f", hours)
            offset = "\(amount) h \(difference > 0 ? "ahead" : "behind")"
        }
        return Result(city: city.title, time: time, detail: "\(day), \(offset)")
    }
}
