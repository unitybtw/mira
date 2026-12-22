import AppKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Mira'nın yapay zekâsı yalnızca bu Mac'te çalışan modellerle konuşur:
/// Apple Intelligence (macOS'in kendi modeli), Ollama ya da LM Studio gibi OpenAI uyumlu yerel bir sunucu.
enum AIProviderKind: String, CaseIterable, Identifiable {
    case apple, ollama, openAI

    var id: String { rawValue }

    var name: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .ollama: "Ollama"
        case .openAI: "LM Studio"
        }
    }

    var detail: String {
        switch self {
        case .apple: "macOS's on-device model. No setup and fast, but small."
        case .ollama: "Models you download with Ollama (Qwen, Llama, Gemma…). More capable, uses RAM."
        case .openAI: "LM Studio or another OpenAI-compatible local server."
        }
    }

    var icon: String {
        switch self {
        case .apple: "apple.intelligence"
        case .ollama: "cpu"
        case .openAI: "server.rack"
        }
    }
}

struct AIMessage: Sendable {
    enum Role: String, Sendable { case system, user, assistant }
    var role: Role
    var content: String
}

enum AIError: LocalizedError {
    case unavailable(String)
    case server(String)
    case badResponse
    case contextTooLong
    case refused

    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): reason
        case .server(let message): "Model error: \(message)"
        case .badResponse: "Couldn't read the model's response."
        case .contextTooLong: "The conversation or page is too long for this model. Clear the chat and try again."
        case .refused: "The model declined to answer this request."
        }
    }
}

/// Ajanın her adımda vermesi gereken yanıtın biçimi.
/// Alanların sırası önemli: model önce önceki adımı değerlendirir, ilerlemeyi not eder, hedefi koyar, sonra eylemi seçer.
enum AgentSchema {
    static let actions = ["search", "navigate", "click", "type", "select", "scroll_down", "scroll_up", "back", "done"]
    static let sites = AgentSites.all.map(\.key)

    struct Field {
        enum Kind { case string, integer, boolean, actions, sites }
        let name: String
        let description: String
        let kind: Kind
        var isOptional = false
    }

    static let fields: [Field] = [
        Field(name: "memory", description: "Facts you found so far that are needed for the final answer.", kind: .string, isOptional: true),
        Field(name: "next_goal", description: "Your immediate next goal in one short sentence, in the task's language.", kind: .string),
        Field(name: "action", description: "The single action to take now.", kind: .actions),
        Field(name: "index", description: "Element number for click, type and select.", kind: .integer, isOptional: true),
        Field(name: "text", description: "search: the query (empty opens the site's home page). navigate: the full URL. type: the text. select: the option. done: your final message to the user. Otherwise empty.", kind: .string),
        Field(name: "site", description: "For search: the site to search on. web means the normal search engine.", kind: .sites, isOptional: true),
        Field(name: "submit", description: "For type: true to press Enter after typing.", kind: .boolean, isOptional: true),
    ]

    /// Küçük modeller için ayrı, dar bir soru: görev şu an bitti mi?
    static let judgeFields: [Field] = [
        Field(name: "observation", description: "One sentence: what the current page shows that matters for the task.", kind: .string),
        Field(name: "complete", description: "true only if the task is fully done right now.", kind: .boolean),
        Field(name: "answer", description: "If complete: the final message for the user, in the task's language, with the requested information.", kind: .string, isOptional: true),
    ]

    static var json: [String: Any] { json(for: fields) }

    static func json(for fields: [Field]) -> [String: Any] {
        var properties: [String: Any] = [:]
        for field in fields {
            var property: [String: Any] = ["description": field.description]
            switch field.kind {
            case .string: property["type"] = "string"
            case .integer: property["type"] = "integer"
            case .boolean: property["type"] = "boolean"
            case .actions: property["type"] = "string"; property["enum"] = actions
            case .sites: property["type"] = "string"; property["enum"] = sites
            }
            properties[field.name] = property
        }
        return ["type": "object", "properties": properties,
                "required": fields.filter { !$0.isOptional }.map(\.name)]
    }
}

/// Ajanın tek adımda arama yapabildiği siteler; arama sonuç sayfası doğrudan açılır.
enum AgentSites {
    struct Site {
        let key: String
        let name: String
        let template: String
        var home: String = ""
    }

    static let all: [Site] = [
        Site(key: "web", name: "Web", template: ""),
        Site(key: "youtube", name: "YouTube", template: "https://www.youtube.com/results?search_query=%@", home: "https://www.youtube.com"),
        Site(key: "wikipedia", name: "Wikipedia", template: "https://{lang}.wikipedia.org/w/index.php?search=%@", home: "https://{lang}.wikipedia.org"),
        Site(key: "google_maps", name: "Google Maps", template: "https://www.google.com/maps/search/%@", home: "https://www.google.com/maps"),
        Site(key: "news", name: "Google News", template: "https://news.google.com/search?q=%@&hl={lang}", home: "https://news.google.com/?hl={lang}"),
        Site(key: "github", name: "GitHub", template: "https://github.com/search?q=%@&type=repositories", home: "https://github.com/trending"),
        Site(key: "stackoverflow", name: "Stack Overflow", template: "https://stackoverflow.com/search?q=%@", home: "https://stackoverflow.com/questions"),
        Site(key: "reddit", name: "Reddit", template: "https://www.reddit.com/search/?q=%@", home: "https://www.reddit.com"),
        Site(key: "x", name: "X", template: "https://x.com/search?q=%@", home: "https://x.com"),
        Site(key: "amazon", name: "Amazon", template: "https://www.amazon.com.tr/s?k=%@", home: "https://www.amazon.com.tr"),
        Site(key: "trendyol", name: "Trendyol", template: "https://www.trendyol.com/sr?q=%@", home: "https://www.trendyol.com"),
        Site(key: "hepsiburada", name: "Hepsiburada", template: "https://www.hepsiburada.com/ara?q=%@", home: "https://www.hepsiburada.com"),
        Site(key: "imdb", name: "IMDb", template: "https://www.imdb.com/find/?q=%@", home: "https://www.imdb.com/chart/moviemeter/"),
        Site(key: "eksisozluk", name: "Ekşi Sözlük", template: "https://eksisozluk.com/?q=%@", home: "https://eksisozluk.com"),
        Site(key: "spotify", name: "Spotify", template: "https://open.spotify.com/search/%@", home: "https://open.spotify.com"),
        Site(key: "hackernews", name: "Hacker News", template: "https://hn.algolia.com/?q=%@", home: "https://news.ycombinator.com"),
    ]

    @MainActor
    static func url(site key: String?, query: String, language: String) -> (URL, String) {
        let lang = ["tr", "en", "de", "fr", "es", "it"].contains(language) ? language : "en"
        let site = all.first(where: { $0.key == key })
        // Boş arama: sitenin ana sayfası ("Hacker News'teki ilk başlıklar" gibi görevler için).
        if query.isEmpty, let site, !site.home.isEmpty,
           let url = URL(string: site.home.replacingOccurrences(of: "{lang}", with: lang)) {
            return (url, site.name)
        }
        guard let site, !site.template.isEmpty else {
            return (URLInput.searchURL(for: query), Preferences.shared.searchEngine.name)
        }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#/"))) ?? query
        let string = site.template.replacingOccurrences(of: "{lang}", with: lang).replacingOccurrences(of: "%@", with: encoded)
        return (URL(string: string) ?? URLInput.searchURL(for: query), site.name)
    }
}

/// Yapılandırılmış JSON çıktısı için sağlayıcıdan bağımsız şema.
indirect enum AIStructuredSchema: Sendable {
    struct Property: Sendable {
        let name: String
        let description: String
        let schema: AIStructuredSchema
        var isOptional = false
    }

    case string
    case integer
    case boolean
    case oneOf(name: String, values: [String])
    case array(AIStructuredSchema)
    case object(name: String, properties: [Property])

    func jsonObject() -> [String: Any] {
        switch self {
        case .string:
            return ["type": "string"]
        case .integer:
            return ["type": "integer"]
        case .boolean:
            return ["type": "boolean"]
        case .oneOf(_, let values):
            return ["type": "string", "enum": values]
        case .array(let item):
            return ["type": "array", "items": item.jsonObject()]
        case .object(_, let properties):
            var map: [String: Any] = [:]
            for property in properties {
                var entry = property.schema.jsonObject()
                entry["description"] = property.description
                map[property.name] = entry
            }
            return [
                "type": "object",
                "properties": map,
                "required": properties.filter { !$0.isOptional }.map(\.name),
            ]
        }
    }
}

/// Yerel bir modelle konuşan istemci.
protocol AIClient: Sendable {
    /// Sayfa içeriği için ayrılabilecek yaklaşık karakter sayısı.
    var pageBudget: Int { get }
    /// Yanıtı akış hâlinde verir; her öğe o ana kadarki metnin tamamıdır.
    func stream(_ messages: [AIMessage]) -> AsyncThrowingStream<String, Error>
    /// Ajan adımı: şemaya uyan bir JSON nesnesi döndürür.
    func decide(_ messages: [AIMessage], fields: [AgentSchema.Field]) async throws -> Data
    /// Genel yapılandırılmış yanıt: iç içe nesne ve dizileri destekler.
    func structured(_ messages: [AIMessage], schema: AIStructuredSchema) async throws -> Data
}

// MARK: - Ayarlar

@MainActor
final class AISettings: ObservableObject {
    static let shared = AISettings()

    enum ServerState: Equatable { case unknown, checking, running, notRunning }

    @Published var provider: AIProviderKind {
        didSet { defaults.set(provider.rawValue, forKey: "mira.ai.provider") }
    }
    @Published var ollamaModel: String {
        didSet { defaults.set(ollamaModel, forKey: "mira.ai.ollamaModel") }
    }
    @Published var openAIBase: String {
        didSet { defaults.set(openAIBase, forKey: "mira.ai.openAIBase") }
    }
    @Published var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: "mira.ai.openAIModel") }
    }
    /// Satın alma, gönderme, silme gibi geri alınamayan adımlardan önce izin istenir.
    @Published var agentConfirms: Bool {
        didSet { defaults.set(agentConfirms, forKey: "mira.ai.confirm") }
    }
    @Published var agentMaxSteps: Int {
        didSet { defaults.set(agentMaxSteps, forKey: "mira.ai.maxSteps") }
    }

    @Published private(set) var ollamaModels: [String] = []
    @Published private(set) var ollamaState: ServerState = .unknown
    @Published private(set) var openAIModels: [String] = []
    @Published private(set) var openAIState: ServerState = .unknown

    private let defaults = UserDefaults.standard

    private init() {
        provider = AIProviderKind(rawValue: defaults.string(forKey: "mira.ai.provider") ?? "") ?? .apple
        ollamaModel = defaults.string(forKey: "mira.ai.ollamaModel") ?? ""
        openAIBase = defaults.string(forKey: "mira.ai.openAIBase") ?? "http://localhost:1234/v1"
        openAIModel = defaults.string(forKey: "mira.ai.openAIModel") ?? ""
        agentConfirms = defaults.object(forKey: "mira.ai.confirm") as? Bool ?? true
        agentMaxSteps = defaults.object(forKey: "mira.ai.maxSteps") as? Int ?? 20
    }

    /// Ayarlar penceresini Yapay Zekâ bölümünde açar.
    static func openSettings() {
        UserDefaults.standard.set("ai", forKey: "mira.settings.pane")
        NSApp.activate()
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    // MARK: Apple Intelligence

    var appleStatus: (isAvailable: Bool, message: String) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return (true, "Ready")
            case .unavailable(.deviceNotEligible):
                return (false, "This Mac doesn't support Apple Intelligence.")
            case .unavailable(.appleIntelligenceNotEnabled):
                return (false, "Turn on Apple Intelligence in System Settings > Apple Intelligence & Siri.")
            case .unavailable(.modelNotReady):
                return (false, "The model is still downloading. Try again in a bit.")
            case .unavailable:
                return (false, "Apple Intelligence isn't available right now.")
            }
        }
        #endif
        return (false, "Apple Intelligence requires macOS 26 or later.")
    }

    /// Kenar panelinde gösterilen kısa ad.
    var modelLabel: String {
        switch provider {
        case .apple: "Apple Intelligence"
        case .ollama: ollamaModel.isEmpty ? "Ollama" : ollamaModel
        case .openAI: openAIModel.isEmpty ? "LM Studio" : openAIModel
        }
    }

    // MARK: Yerel sunucular

    func refresh() async {
        async let ollama: Void = refreshOllama()
        async let openAI: Void = refreshOpenAI()
        _ = await (ollama, openAI)
    }

    /// Sunucu bu Mac'te ya da yerel ağda mı? Değilse sorular ve sayfa metni dışarı gider; Ayarlar uyarır.
    /// Adres henüz yazılmadıysa ya da geçersizse uyarı gösterilmez.
    var isOpenAIBaseLocal: Bool {
        guard let host = URL(string: openAIBase)?.host()?.lowercased(), !host.isEmpty else { return true }
        return AIAssistant.isLocalOrPrivateHost(host)
    }

    func refreshOllama() async {
        ollamaState = .checking
        guard let data = await Self.get(URL(string: "http://127.0.0.1:11434/api/tags")!),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            ollamaState = .notRunning
            ollamaModels = []
            return
        }
        ollamaState = .running
        ollamaModels = models.compactMap { $0["name"] as? String }
            .filter { !$0.contains("embed") }
            .sorted()
        if !ollamaModels.contains(ollamaModel) { ollamaModel = ollamaModels.first ?? "" }
    }

    func refreshOpenAI() async {
        openAIState = .checking
        guard let base = URL(string: openAIBase),
              let data = await Self.get(base.appending(path: "models")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["data"] as? [[String: Any]] else {
            openAIState = .notRunning
            openAIModels = []
            return
        }
        openAIState = .running
        openAIModels = models.compactMap { $0["id"] as? String }
            .filter { !$0.contains("embed") }
        if !openAIModels.contains(openAIModel) { openAIModel = openAIModels.first ?? "" }
    }

    private static func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    // MARK: İstemci

    /// Seçili sağlayıcıyla konuşan istemci; kullanılamıyorsa nedenini söyleyen bir hata fırlatır.
    func makeClient() async throws -> AIClient {
        switch provider {
        case .apple:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) {
                let status = appleStatus
                guard status.isAvailable else { throw AIError.unavailable(status.message) }
                return AppleClient()
            }
            #endif
            throw AIError.unavailable(appleStatus.message)
        case .ollama:
            await refreshOllama()
            guard ollamaState == .running else {
                throw AIError.unavailable("Ollama isn't running. Open the Ollama app or run `ollama serve` in Terminal.")
            }
            guard !ollamaModel.isEmpty else {
                throw AIError.unavailable("Ollama has no models. Download one in Terminal, for example `ollama pull qwen3:4b`.")
            }
            return OllamaClient(model: ollamaModel)
        case .openAI:
            await refreshOpenAI()
            guard openAIState == .running, let base = URL(string: openAIBase) else {
                throw AIError.unavailable("No server at \(openAIBase). In LM Studio, open Developer > Start Server.")
            }
            guard !openAIModel.isEmpty else {
                throw AIError.unavailable("No model loaded on the server. Load one in LM Studio.")
            }
            return OpenAIClient(base: base, model: openAIModel)
        }
    }
}

// MARK: - Apple Intelligence

#if canImport(FoundationModels)
@available(macOS 26.0, *)
struct AppleClient: AIClient {
    /// Modelin bağlamı 8 192 sözcükçük; talimatlara, geçmişe ve yanıta da yer kalsın diye sayfaya küçük bir pay ayrılır.
    var pageBudget: Int { 5_500 }

    func stream(_ messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        let (instructions, prompt) = Self.fold(messages)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = LanguageModelSession(instructions: instructions)
                    for try await snapshot in session.streamResponse(to: prompt) {
                        continuation.yield(snapshot.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.map(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func decide(_ messages: [AIMessage], fields: [AgentSchema.Field]) async throws -> Data {
        let properties = fields.map { field -> AIStructuredSchema.Property in
            let schema: AIStructuredSchema = switch field.kind {
            case .string: .string
            case .integer: .integer
            case .boolean: .boolean
            case .actions: .oneOf(name: "Action", values: AgentSchema.actions)
            case .sites: .oneOf(name: "Site", values: AgentSchema.sites)
            }
            return .init(name: field.name, description: field.description, schema: schema, isOptional: field.isOptional)
        }
        return try await structured(messages, schema: .object(name: "AgentStep", properties: properties))
    }

    func structured(_ messages: [AIMessage], schema: AIStructuredSchema) async throws -> Data {
        let (instructions, prompt) = Self.fold(messages)
        do {
            let root = Self.buildSchema(schema)
            let generationSchema = try GenerationSchema(root: root, dependencies: [])
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt, schema: generationSchema,
                                                     options: GenerationOptions(temperature: 0))
            return Data(response.content.jsonString.utf8)
        } catch {
            throw Self.map(error)
        }
    }

    private static func buildSchema(_ schema: AIStructuredSchema) -> DynamicGenerationSchema {
        switch schema {
        case .string:
            return .init(type: String.self)
        case .integer:
            return .init(type: Int.self)
        case .boolean:
            return .init(type: Bool.self)
        case .oneOf(let name, let values):
            return .init(name: name, anyOf: values)
        case .array(let item):
            return .init(arrayOf: buildSchema(item))
        case .object(let name, let properties):
            return .init(name: name, properties: properties.map {
                .init(name: $0.name, description: $0.description, schema: buildSchema($0.schema), isOptional: $0.isOptional)
            })
        }
    }

    /// Apple'ın oturumu tek bir talimat ve bir istem alır; önceki mesajlar isteme yazılır.
    private static func fold(_ messages: [AIMessage]) -> (String, String) {
        let instructions = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n\n")
        let turns = messages.filter { $0.role != .system }
        guard let last = turns.last else { return (instructions, "") }
        let history = turns.dropLast().map { ($0.role == .user ? "User: " : "Assistant: ") + $0.content }
        let prompt = history.isEmpty ? last.content
            : "Previous conversation:\n" + history.joined(separator: "\n\n") + "\n\nUser: " + last.content
        return (instructions, prompt)
    }

    private static func map(_ error: Error) -> Error {
        guard let error = error as? LanguageModelSession.GenerationError else { return error }
        switch error {
        case .exceededContextWindowSize: return AIError.contextTooLong
        case .guardrailViolation, .refusal: return AIError.refused
        case .unsupportedLanguageOrLocale: return AIError.unavailable("Apple Intelligence doesn't support this language.")
        case .assetsUnavailable: return AIError.unavailable("The Apple Intelligence model isn't ready yet.")
        case .rateLimited: return AIError.unavailable("Apple Intelligence is busy. Try again in a bit.")
        default: return AIError.server(error.localizedDescription)
        }
    }
}
#endif

// MARK: - Ollama

struct OllamaClient: AIClient {
    let model: String
    private static let base = URL(string: "http://127.0.0.1:11434/api/chat")!
    var pageBudget: Int { 16_000 }

    private func request(_ messages: [AIMessage], stream: Bool, format: [String: Any]? = nil) throws -> URLRequest {
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": stream,
            "keep_alive": "15m",
            "options": ["num_ctx": 16_384, "temperature": format == nil ? 0.6 : 0],
        ]
        if let format { body["format"] = format }
        var request = URLRequest(url: Self.base)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func stream(_ messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request(messages, stream: true))
                    var text = ""
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw AIError.server(Self.errorMessage(body) ?? "HTTP \(http.statusCode)")
                    }
                    for try await line in bytes.lines {
                        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                        if let error = json["error"] as? String { throw AIError.server(error) }
                        if let message = json["message"] as? [String: Any], let piece = message["content"] as? String {
                            text += piece
                            continuation.yield(AIText.stripThinking(text))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AIText.network(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func decide(_ messages: [AIMessage], fields: [AgentSchema.Field]) async throws -> Data {
        try await requestJSON(messages, format: AgentSchema.json(for: fields))
    }

    func structured(_ messages: [AIMessage], schema: AIStructuredSchema) async throws -> Data {
        try await requestJSON(messages, format: schema.jsonObject())
    }

    private func requestJSON(_ messages: [AIMessage], format: [String: Any]) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: request(messages, stream: false, format: format))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard status == 200 else {
                let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                throw AIError.server((json?["error"] as? String) ?? (raw?.isEmpty == false ? String(raw!.prefix(200)) : "HTTP \(status)"))
            }
            guard let message = json?["message"] as? [String: Any], let content = message["content"] as? String else {
                throw AIError.badResponse
            }
            return try AIText.extractJSON(content)
        } catch {
            throw AIText.network(error)
        }
    }

    private static func errorMessage(_ body: String) -> String? {
        (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["error"] as? String
    }
}

// MARK: - OpenAI uyumlu (LM Studio)

struct OpenAIClient: AIClient {
    let base: URL
    let model: String
    var pageBudget: Int { 14_000 }

    private func request(_ messages: [AIMessage], stream: Bool, structured: [String: Any]?, schemaName: String = "agent_step") throws -> URLRequest {
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": stream,
            "temperature": structured == nil ? 0.6 : 0,
        ]
        if let structured {
            body["response_format"] = ["type": "json_schema",
                                       "json_schema": ["name": schemaName, "strict": false, "schema": structured]]
        }
        var request = URLRequest(url: base.appending(path: "chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func stream(_ messages: [AIMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request(messages, stream: true, structured: nil))
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        throw AIError.server("HTTP \(http.statusCode)")
                    }
                    var text = ""
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                              let choice = (json["choices"] as? [[String: Any]])?.first,
                              let delta = choice["delta"] as? [String: Any],
                              let piece = delta["content"] as? String else { continue }
                        text += piece
                        continuation.yield(AIText.stripThinking(text))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AIText.network(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func decide(_ messages: [AIMessage], fields: [AgentSchema.Field]) async throws -> Data {
        try await requestJSON(messages, schemaName: "agent_step", structured: AgentSchema.json(for: fields))
    }

    func structured(_ messages: [AIMessage], schema: AIStructuredSchema) async throws -> Data {
        let name: String = if case .object(let title, _) = schema { title } else { "structured_response" }
        return try await requestJSON(messages, schemaName: name, structured: schema.jsonObject())
    }

    private func requestJSON(_ messages: [AIMessage], schemaName: String, structured: [String: Any]) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(
                for: request(messages, stream: false, structured: structured, schemaName: schemaName)
            )
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard status == 200 else {
                let msg = ((json?["error"] as? [String: Any])?["message"] as? String)
                    ?? (json?["error"] as? String)
                    ?? "HTTP \(status)"
                throw AIError.server(msg)
            }
            guard let choice = (json?["choices"] as? [[String: Any]])?.first,
                  let message = choice["message"] as? [String: Any],
                  let content = message["content"] as? String else { throw AIError.badResponse }
            return try AIText.extractJSON(content)
        } catch {
            throw AIText.network(error)
        }
    }
}

// MARK: - Yardımcılar

enum AIText {
    /// Düşünen modellerin <think>…</think> bölümü kullanıcıya gösterilmez.
    static func stripThinking(_ text: String) -> String {
        var result = text
        while let start = result.range(of: "<think>") {
            if let end = result.range(of: "</think>", range: start.upperBound..<result.endIndex) {
                result.removeSubrange(start.lowerBound..<end.upperBound)
            } else {
                result.removeSubrange(start.lowerBound..<result.endIndex)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Yanıtın içindeki ilk JSON nesnesini çıkarır (model kod bloğu ya da açıklama eklese bile).
    static func extractJSON(_ text: String) throws -> Data {
        let clean = stripThinking(text)
        guard let start = clean.firstIndex(of: "{"), let end = clean.lastIndex(of: "}"), start < end else {
            throw AIError.badResponse
        }
        return Data(clean[start...end].utf8)
    }

    static func network(_ error: Error) -> Error {
        if let error = error as? URLError {
            switch error.code {
            case .cannotConnectToHost, .networkConnectionLost, .cannotFindHost:
                return AIError.unavailable("Couldn't connect to the local model server. Make sure it's running.")
            case .timedOut:
                return AIError.unavailable("The model took too long to respond. Try a smaller model.")
            case .cancelled:
                return CancellationError()
            default: break
            }
        }
        return error
    }
}
