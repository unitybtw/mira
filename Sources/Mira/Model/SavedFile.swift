import Foundation

/// JSON olarak saklanan bir liste dosyası. Dosya bozuksa sağlam kayıtlar kurtarılır ve üzerine yazılmadan önce
/// aslı aynı klasörde "<ad>.corrupt-<tarih>.json" adıyla kenara ayrılır.
struct SavedFile {
    let url: URL
    private var isDamaged = false

    init(url: URL) { self.url = url }

    /// Dosya yoksa nil. Önce her zamanki gibi çözülür; `recover` yalnızca bu başarısız olursa çalışır.
    mutating func load<Value: Decodable>(_ type: Value.Type, recover: (Data) -> Value) -> Value? {
        guard let data = try? Data(contentsOf: url) else {
            isDamaged = FileManager.default.fileExists(atPath: url.path)
            return nil
        }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        isDamaged = true
        return recover(data)
    }

    mutating func save(_ value: some Encodable) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        if isDamaged {
            // Bozuk dosya kenara alınamıyorsa üzerine yazılmaz; sonraki kayıtta yeniden denenir.
            if FileManager.default.fileExists(atPath: url.path),
               (try? FileManager.default.moveItem(at: url, to: asideURL)) == nil { return }
            isDamaged = false
        }
        try? data.write(to: url, options: .atomic)
    }

    private var asideURL: URL {
        let name = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent()
            .appendingPathComponent("\(name).corrupt-\(Self.stamp.string(from: Date())).json")
    }

    /// Kullanıcı verisini sildi: kenara ayrılmış bozuk kopyalarda da iz kalmaz.
    mutating func removeAsideCopies() {
        isDamaged = false
        let folder = url.deletingLastPathComponent(), prefix = url.deletingPathExtension().lastPathComponent + ".corrupt-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".json") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    // MARK: - Kurtarma

    /// Kurtarırken bundan uzun bir kayıt aranmaz; kapanmayan bir ayraç bütün dosyayı tekrar tekrar taratmasın.
    private static let maxRecordLength = 65_536

    /// Verideki her {…} bloğunu ayrı ayrı çözer. JSON'un kendisi bozuk ya da yarım kalmış olsa da sağlam kayıtlar bulunur.
    static func records<Record: Decodable>(_ type: Record.Type, in data: Data) -> [Record] {
        let bytes = [UInt8](data), decoder = JSONDecoder()
        var found: [Record] = [], start = 0
        while let open = bytes[start...].firstIndex(of: UInt8(ascii: "{")) {
            if let close = closingBrace(in: bytes, from: open),
               let record = try? decoder.decode(type, from: Data(bytes[open...close])) {
                found.append(record)
                start = close + 1
            } else {
                start = open + 1
            }
        }
        return found
    }

    private static func closingBrace(in bytes: [UInt8], from open: Int) -> Int? {
        var depth = 0, isInString = false, isEscaped = false
        for index in open..<min(bytes.count, open + maxRecordLength) {
            let byte = bytes[index]
            if isInString {
                if isEscaped { isEscaped = false }
                else if byte == UInt8(ascii: "\\") { isEscaped = true }
                else if byte == UInt8(ascii: "\"") { isInString = false }
            } else if byte == UInt8(ascii: "\"") {
                isInString = true
            } else if byte == UInt8(ascii: "{") {
                depth += 1
            } else if byte == UInt8(ascii: "}") {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }
}
