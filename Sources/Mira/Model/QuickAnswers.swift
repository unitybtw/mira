import Foundation

/// Chrome'daki site arama kısayolları: "yt kedi videoları" doğrudan YouTube'da arar.
enum SiteShortcuts {
    struct Shortcut {
        let keyword: String
        let site: String
        let name: String
        var custom: CustomShortcut?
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
    @MainActor
    static func match(_ text: String) -> (Shortcut, String)? {
        let parts = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first, let shortcut = shortcut(for: first.lowercased()) else { return nil }
        let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        // "x" ya da "r" tek başına yazılınca kısayol değil, normal arama sayılır.
        if rest.isEmpty && shortcut.keyword.count < 2 { return nil }
        return (shortcut, rest)
    }

    /// Kullanıcının kısayolu aynı kelimenin hazır kısayolundan önce gelir.
    @MainActor
    private static func shortcut(for keyword: String) -> Shortcut? {
        if let custom = CustomShortcuts.shared.all.first(where: { $0.keyword == keyword }) {
            return Shortcut(keyword: keyword, site: "", name: custom.name, custom: custom)
        }
        return all.first { $0.keyword == keyword }
    }

    @MainActor
    static func url(for shortcut: Shortcut, query: String) -> URL {
        if let custom = shortcut.custom { return custom.url(for: query) ?? URLInput.searchURL(for: query) }
        let language = PageTranslator.defaultTarget.languageCode?.identifier ?? "en"
        return AgentSites.url(site: shortcut.site, query: query, language: language).0
    }
}

/// Hesap, yüzde, birim ve saat yanıtlarının ortak metin işleri.
private enum QuickText {
    /// Küçük harfe çevirir; Türkçe "İ" ve "ı" da "i" olur ("İstanbul", "MISIR").
    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "İ", with: "i").lowercased()
            .replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "’", with: "'")
    }

    /// "1.250,50" ve "1,250.50" → "1250.50", "2,5" → "2.5", "1,250" → "1250". Sayı olarak okunamıyorsa nil ("1,2,3", "41,").
    static func number(_ raw: String) -> String? {
        let dots = raw.filter { $0 == "." }.count, commas = raw.filter { $0 == "," }.count
        guard !raw.hasSuffix(","), raw.contains(where: \.isNumber) else { return nil }
        if dots > 0, commas > 0 {
            // İkisi de varsa sondaki ondalık, öteki binlik ayırıcıdır.
            guard let last = raw.lastIndex(where: { $0 == "." || $0 == "," }) else { return nil }
            let separator: Character = raw[last] == "." ? "," : "."
            return grouped(raw[..<last], by: separator).map { $0 + "." + raw[raw.index(after: last)...] }
        }
        if commas > 0 { return grouped(raw[...], by: ",") ?? (commas == 1 ? raw.replacingOccurrences(of: ",", with: ".") : nil) }
        if dots > 1 { return isIPAddress(raw) ? nil : grouped(raw[...], by: ".") }
        return raw
    }

    /// Üçerli gruplanmış tam sayıyı birleştirir: "1,250,000" → "1250000". Sıfırla başlayan ("0,125") binlik olamaz.
    private static func grouped(_ text: Substring, by separator: Character) -> String? {
        let groups = text.split(separator: separator, omittingEmptySubsequences: false)
        guard groups.count > 1, let first = groups.first, (1...3).contains(first.count), first.first != "0",
              groups.dropFirst().allSatisfy({ $0.count == 3 }), groups.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        return groups.joined()
    }

    /// "192.168.100.200" binlik ayırıcılı bir sayı değildir; "10.000.000.000" ise öyledir.
    private static func isIPAddress(_ text: String) -> Bool {
        let parts = text.split(separator: ".")
        return parts.count == 4 && parts.allSatisfy { part in UInt8(part).map { String($0) == part } ?? false }
    }
}

/// Chrome ve Arc'taki gibi komut çubuğunda hesap: "12*(3+4)", "2^10", "%18 of 250", "sqrt 2".
enum QuickCalculator {
    /// Metin bir hesap gibi görünüyorsa sonucunu döndürür.
    static func evaluate(_ text: String) -> Double? {
        var expression = text.trimmingCharacters(in: .whitespaces)
        if expression.hasPrefix("=") { expression.removeFirst() }
        expression = QuickText.fold(expression)
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")
            .replacingOccurrences(of: "kök", with: "sqrt")
        // "%18 of 250" / "250'nin %18'i"
        if let percent = percentOf(expression) { return percent }
        // En az bir işlem ya da fonksiyon olmalı; tek sayı ya da tek yüzde ("50%") hesap sayılmaz.
        let hasOperator = expression.dropFirst().contains { "+-*/^%".contains($0) }
            || ["sqrt", "sin", "cos", "tan", "log", "ln", "pi"].contains { expression.contains($0) }
        guard hasOperator, expression.allSatisfy({ "0123456789.,+-*/^%() sqrtincoaglpe".contains($0) }),
              !expression.trimmingCharacters(in: percentSigns).allSatisfy({ $0.isNumber || ".,".contains($0) }),
              !isDateOrPhone(expression), let normalized = normalizeNumbers(expression) else { return nil }
        var parser = Parser(Array(normalized.filter { $0 != " " }))
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    private static let percentSigns = CharacterSet(charactersIn: "% ")

    // MARK: - Tarih ve telefon

    private static let dateRegex = try? NSRegularExpression(pattern: #"^(\d{1,4})([-/.])(\d{1,2})\2(\d{1,4})$"#)
    /// "2024-12-18 - 2024-12-20"
    private static let dateRangeRegex = try? NSRegularExpression(
        pattern: #"^\d{1,4}([-/.])\d{1,2}\1\d{1,4} ?- ?\d{1,4}\1\d{1,2}\1\d{1,4}$"#)
    private static let yearRangeRegex = try? NSRegularExpression(pattern: #"^(\d{4}) ?- ?(\d{4})$"#)
    /// "+90 555-123-4567", "0212-555-12-34", "555-1234", "555 123-4567", "555-123-4567", "1-800-555-0199".
    private static let phoneRegex = try? NSRegularExpression(
        pattern: #"^(?:\+(?:[ -]*\d){8,}|0\d(?:[ -]*\d){5,}|(?:\d{3} )?\d{3}-\d{4}|\d{3}-\d{2,3}-\d{4}|(?=(?:-?\d){10,}$)\d{1,4}(?:-\d{1,4}){3,})$"#)

    /// "2024-12-18", "24/7/365", "2019-2024" ya da telefon numarası gibi görünen metin hesap sayılmaz; "7.5/2" ve "1000-250" hesaptır.
    private static func isDateOrPhone(_ text: String) -> Bool {
        if let parts = groups(dateRegex, in: text), let a = Int(parts[0]), let b = Int(parts[2]), let c = Int(parts[3]), b <= 31 {
            if parts[0].count == 4 ? c <= 31 : a <= 31 && parts[3].count > 1 { return true }
        }
        if let years = groups(yearRangeRegex, in: text), let from = Int(years[0]), let to = Int(years[1]),
           from >= 1000, from < to, to <= 2100 { return true }
        return groups(dateRangeRegex, in: text) != nil || groups(phoneRegex, in: text) != nil
    }

    private static func groups(_ regex: NSRegularExpression?, in text: String) -> [String]? {
        guard let match = regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    // MARK: - Sayılar

    /// "1 250 000": boşlukla üçerli gruplanmış sayı.
    private static let spacedNumber = #/\b[1-9]\d{0,2}(?: \d{3})+(?! *\d)/#
    private static let numberPair = #/[\d.,] +[\d.,]/#
    private static let number = #/[\d.,]+/#

    /// Bütün sayıları "1250.5" biçimine getirir. Yan yana iki sayı ("3 4 * 2", "1, 2") hesap sayılmaz.
    private static func normalizeNumbers(_ text: String) -> String? {
        let joined = text.replacing(spacedNumber) { $0.output.filter { $0 != " " } }
        guard !joined.contains(numberPair) else { return nil }
        var isValid = true
        let result = joined.replacing(number) { match -> String in
            guard let plain = QuickText.number(String(match.output)) else { isValid = false; return "" }
            return plain
        }
        return isValid ? result : nil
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

    /// Eklerdeki "ı" sadeleştirilirken "i" olur: "nın" → "nin", "sı" → "si".
    private static let percentRegexes: [(regex: NSRegularExpression, percent: Int, base: Int)] = [
        (#"^%\s*([\d.,]+)(?:\s+|\s*(?:of|'?n?[iuü]n)\s*)([\d.,]+)$"#, 0, 1),
        (#"^([\d.,]+)\s*%\s*of\s*([\d.,]+)$"#, 0, 1),
        (#"^([\d.,]+)\s*'?n?[iuü]n\s*%\s*([\d.,]+)\s*(?:'?s?[iuü])?$"#, 1, 0),
    ].compactMap { pattern, percent, base in
        (try? NSRegularExpression(pattern: pattern)).map { ($0, percent, base) }
    }

    private static func percentOf(_ text: String) -> Double? {
        guard text.contains("%") else { return nil }
        for (regex, percentIndex, baseIndex) in percentRegexes {
            guard let parts = groups(regex, in: text),
                  let percent = QuickText.number(parts[percentIndex]).flatMap(Double.init),
                  let base = QuickText.number(parts[baseIndex]).flatMap(Double.init) else { continue }
            return base * percent / 100
        }
        return nil
    }

    /// Öncelik sırasıyla: toplama/çıkarma, çarpma/bölme/mod, yüzde, tekli eksi, üs (sağdan), fonksiyonlar ve parantez.
    private struct Parser {
        let chars: [Character]
        var index = 0
        init(_ chars: [Character]) { self.chars = chars }

        var isAtEnd: Bool { index >= chars.count }
        private var current: Character? { index < chars.count ? chars[index] : nil }

        mutating func parseExpression() -> Double? {
            guard var (value, isPercent) = parseTerm() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                // "200 + 10%": yüzde soldaki değerin yüzdesidir. "10% + 5%" ise düz toplanır.
                let amount = rhs.isPercent && !isPercent ? value * rhs.value : rhs.value
                value = op == "+" ? value + amount : value - amount
                isPercent = isPercent && rhs.isPercent
            }
            return value
        }

        /// `isPercent`: terim yalnızca bir yüzdeden oluşuyor ("10%").
        mutating func parseTerm() -> (value: Double, isPercent: Bool)? {
            guard var (value, isPercent) = parseFactor() else { return nil }
            while let op = current, op == "*" || op == "/" || op == "%" {
                index += 1
                guard let rhs = parseFactor()?.value else { return nil }
                switch op {
                case "*": value *= rhs
                case "/": value /= rhs
                default: value = value.truncatingRemainder(dividingBy: rhs)
                }
                isPercent = false
            }
            return (value, isPercent)
        }

        /// Sayıdan sonraki "%", ardından başka bir sayı gelmiyorsa yüzdedir; geliyorsa mod.
        mutating func parseFactor() -> (value: Double, isPercent: Bool)? {
            guard let value = parseUnary() else { return nil }
            guard current == "%", index + 1 == chars.count || ")+-*/".contains(chars[index + 1]) else { return (value, false) }
            index += 1
            return (value / 100, true)
        }

        mutating func parseUnary() -> Double? {
            if current == "-" { index += 1; return parseUnary().map { -$0 } }
            if current == "+" { index += 1; return parseUnary() }
            return parsePower()
        }

        /// Üs tekli eksiden önce gelir: "-2^2" = -4, "2^-1" = 0.5.
        mutating func parsePower() -> Double? {
            guard let base = parsePrimary() else { return nil }
            guard current == "^" else { return base }
            index += 1
            return parseUnary().map { pow(base, $0) }
        }

        /// Fonksiyonun parantezsiz değeri: "sqrt 2", "sin -1".
        mutating func parseArgument() -> Double? {
            if current == "-" { index += 1; return parseArgument().map { -$0 } }
            if current == "+" { index += 1; return parseArgument() }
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
                guard let argument = parseArgument() else { return nil }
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
        Unit(symbol: "mm", dimension: .length, factor: 0.001, aliases: ["mm", "milimetre", "milim", "millimeter", "millimeters", "millimetre", "millimetres"]),
        Unit(symbol: "cm", dimension: .length, factor: 0.01, aliases: ["cm", "santim", "santimetre", "centimeter", "centimeters", "centimetre", "centimetres"]),
        Unit(symbol: "m", dimension: .length, factor: 1, aliases: ["m", "metre", "meter", "metres", "meters"]),
        Unit(symbol: "km", dimension: .length, factor: 1000, aliases: ["km", "kilometre", "kilometer", "kilometers", "kilometres"]),
        Unit(symbol: "in", dimension: .length, factor: 0.0254, aliases: ["in", "inç", "inch", "inches", "\""]),
        Unit(symbol: "ft", dimension: .length, factor: 0.3048, aliases: ["ft", "feet", "foot", "fit"]),
        Unit(symbol: "yd", dimension: .length, factor: 0.9144, aliases: ["yd", "yds", "yard", "yards", "yarda"]),
        Unit(symbol: "mi", dimension: .length, factor: 1609.344, aliases: ["mi", "mil", "mile", "miles"]),
        Unit(symbol: "nmi", dimension: .length, factor: 1852, aliases: ["nmi", "denizmili", "deniz mili", "nautical mile", "nautical miles"]),

        Unit(symbol: "mg", dimension: .mass, factor: 0.000001, aliases: ["mg", "miligram", "milligram", "milligrams"]),
        Unit(symbol: "g", dimension: .mass, factor: 0.001, aliases: ["g", "gr", "gram", "grams"]),
        Unit(symbol: "kg", dimension: .mass, factor: 1, aliases: ["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms"]),
        Unit(symbol: "t", dimension: .mass, factor: 1000, aliases: ["t", "ton", "tons", "tonne", "tonnes"]),
        Unit(symbol: "oz", dimension: .mass, factor: 0.028349523125, aliases: ["oz", "ons", "ounce", "ounces"]),
        Unit(symbol: "lb", dimension: .mass, factor: 0.45359237, aliases: ["lb", "lbs", "pound", "pounds", "libre"]),

        Unit(symbol: "ml", dimension: .volume, factor: 0.001, aliases: ["ml", "mililitre", "milliliter", "milliliters", "millilitre", "millilitres"]),
        Unit(symbol: "L", dimension: .volume, factor: 1, aliases: ["l", "lt", "litre", "liter", "liters", "litres"]),
        Unit(symbol: "gal", dimension: .volume, factor: 3.785411784, aliases: ["gal", "galon", "gallon", "gallons"]),
        Unit(symbol: "cups", dimension: .volume, factor: 0.24, aliases: ["cup", "cups", "bardak", "su bardağı"]),
        Unit(symbol: "fl oz", dimension: .volume, factor: 0.0295735295625, aliases: ["floz", "fl oz", "fl. oz", "fluid ounce", "fluid ounces", "sıvı ons"]),

        Unit(symbol: "m²", dimension: .area, factor: 1, aliases: ["m2", "m²", "metrekare", "sqm", "square meter", "square meters", "square metre", "square metres"]),
        Unit(symbol: "km²", dimension: .area, factor: 1_000_000, aliases: ["km2", "km²", "kilometrekare", "square kilometer", "square kilometers", "square kilometre", "square kilometres"]),
        Unit(symbol: "dönüm", dimension: .area, factor: 1000, aliases: ["dönüm", "donum"]),
        Unit(symbol: "ha", dimension: .area, factor: 10_000, aliases: ["ha", "hektar", "hectare", "hectares"]),
        Unit(symbol: "ft²", dimension: .area, factor: 0.09290304, aliases: ["ft2", "ft²", "sqft", "sq ft", "square foot", "square feet"]),
        Unit(symbol: "acres", dimension: .area, factor: 4046.8564224, aliases: ["acre", "akre", "acres"]),

        Unit(symbol: "km/h", dimension: .speed, factor: 1 / 3.6, aliases: ["km/h", "kmh", "km/sa", "kph", "kilometers per hour", "kilometres per hour"]),
        Unit(symbol: "m/s", dimension: .speed, factor: 1, aliases: ["m/s", "mps", "m/sn", "meters per second", "metres per second"]),
        Unit(symbol: "mph", dimension: .speed, factor: 0.44704, aliases: ["mph", "miles per hour"]),
        Unit(symbol: "kn", dimension: .speed, factor: 0.514444, aliases: ["knot", "kn", "knots", "deniz mili/sa"]),

        Unit(symbol: "B", dimension: .data, factor: 1, aliases: ["b", "byte", "bytes", "bayt"]),
        Unit(symbol: "KB", dimension: .data, factor: 1e3, aliases: ["kb", "kilobayt", "kilobyte", "kilobytes"]),
        Unit(symbol: "MB", dimension: .data, factor: 1e6, aliases: ["mb", "megabayt", "megabyte", "megabytes"]),
        Unit(symbol: "GB", dimension: .data, factor: 1e9, aliases: ["gb", "gigabayt", "gigabyte", "gigabytes"]),
        Unit(symbol: "TB", dimension: .data, factor: 1e12, aliases: ["tb", "terabayt", "terabyte", "terabytes"]),
        Unit(symbol: "GiB", dimension: .data, factor: 1_073_741_824, aliases: ["gib", "gibibyte", "gibibytes"]),
        Unit(symbol: "MiB", dimension: .data, factor: 1_048_576, aliases: ["mib", "mebibyte", "mebibytes"]),

        Unit(symbol: "s", dimension: .time, factor: 1, aliases: ["s", "sn", "saniye", "sec", "secs", "second", "seconds"]),
        Unit(symbol: "min", dimension: .time, factor: 60, aliases: ["dk", "dakika", "min", "mins", "minute", "minutes"]),
        Unit(symbol: "h", dimension: .time, factor: 3600, aliases: ["sa", "saat", "h", "hr", "hrs", "hour", "hours"]),
        Unit(symbol: "days", dimension: .time, factor: 86400, aliases: ["gün", "gun", "day", "days"]),
        Unit(symbol: "weeks", dimension: .time, factor: 604_800, aliases: ["hafta", "week", "weeks"]),
        Unit(symbol: "years", dimension: .time, factor: 31_557_600, aliases: ["yıl", "year", "years"]),

        Unit(symbol: "°C", dimension: .temperature, factor: 1, aliases: ["c", "°c", "celsius", "centigrade", "santigrat", "derece", "santigrat derece", "degrees celsius", "degrees c"]),
        Unit(symbol: "°F", dimension: .temperature, factor: 1, aliases: ["f", "°f", "fahrenheit", "fahrenhayt", "degrees fahrenheit", "degrees f"]),
        Unit(symbol: "K", dimension: .temperature, factor: 1, aliases: ["k", "kelvin", "kelvins"]),
    ]

    private static let unitsByName: [String: Unit] = Dictionary(
        units.flatMap { unit in unit.aliases.map { (QuickText.fold($0), unit) } }, uniquingKeysWith: { first, _ in first })

    private static let conversionRegex = try? NSRegularExpression(pattern: #"^(-?[0-9][0-9.,]*)\s*([^\s0-9].*)$"#)
    private static let connectors: Set<String> = ["to", "in", "into", "=", "->", "→", "kaç", "kac", "ise"]

    /// "fl oz to ml" → (fl oz, ml). Birim adlarında boşluk olabildiği için her bölünme denenir.
    private static func unitPair(in text: String) -> (from: Unit, to: Unit)? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if let last = words.last, last.hasSuffix("?") {
            words.removeLast()
            if last.count > 1 { words.append(String(last.dropLast())) }
        }
        if let last = words.last, last == "eder" || last == "yapar" { words.removeLast() }
        guard (2...8).contains(words.count) else { return nil }
        for split in 1..<words.count {
            guard let from = unitsByName[words[..<split].joined(separator: " ")] else { continue }
            // "5 km in": "in" bağlaç da birim de olabilir.
            let starts = connectors.contains(words[split]) ? [split + 1, split] : [split]
            for start in starts {
                if let to = unitsByName[words[start...].joined(separator: " ")],
                   from.dimension == to.dimension, from.symbol != to.symbol { return (from, to) }
            }
        }
        return nil
    }

    private static func number(_ text: String) -> Double? {
        let isNegative = text.hasPrefix("-")
        return QuickText.number(isNegative ? String(text.dropFirst()) : text).flatMap(Double.init).map { isNegative ? -$0 : $0 }
    }

    /// "5 km mil", "5km to mi", "100 f in c", "1 gb kaç mb", "72°f c", "8 fl oz to ml".
    static func convert(_ text: String) -> Result? {
        let text = text.trimmingCharacters(in: .whitespaces)
        // Hızlı ön eleme: rakamla başlamayan metinler için düzenli ifade hiç çalıştırılmaz.
        guard let first = text.first, first.isNumber || first == "-",
              let regex = conversionRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let unitsRange = Range(match.range(at: 2), in: text),
              let number = number(String(text[numberRange])),
              let (from, to) = unitPair(in: QuickText.fold(String(text[unitsRange])))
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
        var query = QuickText.fold(text).trimmingCharacters(in: .whitespaces)
        let markers = ["what time is it in", "what's the time in", "whats the time in", "current time in",
                       "saat kaç", "saat kac", "saati", "saat", "time in", "time"]
        guard markers.contains(where: { query.contains($0) }) else { return nil }
        for marker in markers { query = query.replacingOccurrences(of: marker, with: " ") }
        query = query.replacingOccurrences(of: "?", with: "").trimmingCharacters(in: .whitespaces)
        for suffix in ["'da", "'de", "'ta", "'te"] where query.hasSuffix(suffix) { query.removeLast(suffix.count) }
        guard !query.isEmpty,
              let city = cities.first(where: { $0.names.contains { QuickText.fold($0) == query } }),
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
