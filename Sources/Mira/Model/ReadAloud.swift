import AVFoundation
import NaturalLanguage
import SwiftUI
import WebKit

/// Sesli oku (Edge'deki gibi): makaleyi ya da seçili metni macOS'un kendi sesleriyle okur.
///
/// Metin okuma modunun çıkardığı makaleden alınır (reklam, menü okunmaz); makale yoksa sayfanın
/// görünen metni okunur. Paragraf paragraf okunduğu için ileri/geri atlanabilir ve ilerleme gösterilir.
/// Her şey bu Mac'te olur; metin hiçbir yere gönderilmez.
@MainActor
final class ReadAloud: NSObject, ObservableObject {
    static let shared = ReadAloud()

    @Published private(set) var tabID: UUID?
    @Published private(set) var title = ""
    @Published private(set) var isPaused = false
    @Published private(set) var isPreparing = false
    @Published private(set) var index = 0
    @Published private(set) var paragraphs: [String] = []
    @Published private(set) var rate: Double = UserDefaults.standard.object(forKey: "mira.readAloud.rate") as? Double ?? 1

    static let rates: [Double] = [0.8, 1, 1.25, 1.5, 1.75, 2]

    private let synthesizer = AVSpeechSynthesizer()
    private var voice: AVSpeechSynthesisVoice?
    /// Duraklatıp hız değiştirince aynı paragraf yeniden başlar; eski konuşmanın bitişi yok sayılır.
    private var generation = 0

    var isActive: Bool { tabID != nil }
    var progress: Double { paragraphs.isEmpty ? 0 : Double(index) / Double(paragraphs.count) }

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    // MARK: - Başlat / durdur

    func toggle(_ tab: BrowserTab?) {
        guard let tab else { return }
        if tabID == tab.id { stop() } else { Task { await start(tab) } }
    }

    func start(_ tab: BrowserTab) async {
        stop()
        let startGen = generation
        withAnimation(BrowserStore.spring) {
            tabID = tab.id
            title = tab.title
            isPreparing = true
        }
        let text = await Self.text(of: tab)
        guard generation == startGen, tabID == tab.id else { return }
        let parts = Self.split(text)
        guard !parts.isEmpty else {
            stop()
            tab.store?.showToast("No text to read on this page", icon: "speaker.slash")
            return
        }
        voice = Self.bestVoice(for: parts.prefix(6).joined(separator: " "))
        withAnimation(BrowserStore.spring) {
            paragraphs = parts
            index = 0
            isPreparing = false
            isPaused = false
        }
        speakCurrent()
    }

    func stop() {
        generation += 1
        activeUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        guard tabID != nil else { return }
        withAnimation(BrowserStore.spring) {
            tabID = nil
            paragraphs = []
            index = 0
            isPaused = false
            isPreparing = false
        }
    }

    /// Okunan sekme kapanınca okuma da biter.
    func stop(ifReading tab: BrowserTab) {
        if tabID == tab.id { stop() }
    }

    func togglePause() {
        guard isActive, !isPreparing else { return }
        if isPaused {
            if synthesizer.isPaused { synthesizer.continueSpeaking() } else { speakCurrent() }
        } else {
            synthesizer.pauseSpeaking(at: .word)
        }
        withAnimation(.easeOut(duration: 0.15)) { isPaused.toggle() }
    }

    func skip(_ offset: Int) {
        guard !paragraphs.isEmpty else { return }
        let next = min(max(index + offset, 0), paragraphs.count - 1)
        withAnimation(.easeOut(duration: 0.2)) { index = next; isPaused = false }
        speakCurrent()
    }

    func cycleRate() {
        let current = Self.rates.firstIndex { abs($0 - rate) < 0.01 } ?? 1
        rate = Self.rates[(current + 1) % Self.rates.count]
        UserDefaults.standard.set(rate, forKey: "mira.readAloud.rate")
        // Hız yeni cümlede değil, hemen duyulsun.
        if isActive, !isPaused, !isPreparing { speakCurrent() }
    }

    private func speakCurrent() {
        guard paragraphs.indices.contains(index) else { stop(); return }
        generation += 1
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: paragraphs[index])
        utterance.voice = voice
        // Sistem hızı doğrusal değil; 1× varsayılan, 2× rahat anlaşılır üst sınır.
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        utterance.rate = Float(min(max(base + (rate - 1) * 0.16, Double(AVSpeechUtteranceMinimumSpeechRate)), Double(AVSpeechUtteranceMaximumSpeechRate)))
        utterance.postUtteranceDelay = 0.12
        activeUtterance = utterance
        synthesizer.speak(utterance)
    }

    private weak var activeUtterance: AVSpeechUtterance?

    fileprivate func didFinishUtterance(_ utterance: AVSpeechUtterance) {
        guard utterance === activeUtterance, isActive, !isPaused else { return }
        if index + 1 < paragraphs.count {
            withAnimation(.easeOut(duration: 0.2)) { index += 1 }
            speakCurrent()
        } else {
            stop()
        }
    }

    // MARK: - Metin

    private static func text(of tab: BrowserTab) async -> String {
        // Seçili bir metin varsa yalnızca o okunur.
        let selection = try? await tab.webView.callAsyncJavaScript(
            "return (window.getSelection() || '').toString()", contentWorld: .defaultClient) as? String
        if let selection, selection.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { return selection }

        if let article = await ReaderMode.extract(from: tab) {
            let body = plainText(fromHTML: article.html)
            if body.count > 200 { return article.title + "\n" + body }
        }
        let visible = try? await tab.webView.callAsyncJavaScript(
            "return document.body ? document.body.innerText : ''", contentWorld: .defaultClient) as? String
        return visible ?? ""
    }

    /// Makale HTML'ini paragraflara ayrılmış düz metne çevirir.
    static func plainText(fromHTML html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: #"<(script|style|figure|figcaption|pre|code|table)[^>]*>[\s\S]*?</\1>"#, with: " ",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"</?(p|br|h[1-6]|li|blockquote|div|section|article|tr)[^>]*>"#, with: "\n",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                        "&rsquo;": "’", "&lsquo;": "‘", "&rdquo;": "”", "&ldquo;": "“", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–"]
        for (entity, value) in entities { text = text.replacingOccurrences(of: entity, with: value) }
        // Sayısal karakter kodları (&#287; gibi).
        while let range = text.range(of: #"&#(x?[0-9a-fA-F]+);"#, options: .regularExpression) {
            let code = text[range].dropFirst(2).dropLast()
            let value = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            text.replaceSubrange(range, with: value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? " ")
        }
        return text
    }

    /// Satırlara böler; çok kısa satırlar (menü, düğme yazıları) atlanır, çok uzunlar cümlelerden bölünür.
    static func split(_ text: String) -> [String] {
        var result: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard line.count >= 3 else { continue }
            if result.isEmpty || line.count > 30 || line.last.map({ ".!?:".contains($0) }) == true {
                result.append(contentsOf: chunks(of: line))
            }
        }
        return result
    }

    private static func chunks(of line: String) -> [String] {
        guard line.count > 600 else { return [line] }
        var parts: [String] = []
        var current = ""
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            if current.count + sentence.count > 500, !current.isEmpty {
                parts.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
            current += sentence
        }
        if !current.isEmpty { parts.append(current.trimmingCharacters(in: .whitespaces)) }
        return parts
    }

    /// Metnin dilindeki en kaliteli ses (Premium > Gelişmiş > Varsayılan).
    private static func bestVoice(for sample: String) -> AVSpeechSynthesisVoice? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let language = recognizer.dominantLanguage?.rawValue ?? "en"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(language.lowercased()) && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }
}

extension ReadAloud: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in ReadAloud.shared.didFinishUtterance(utterance) }
    }
}

// MARK: - Oynatıcı

/// Kenar çubuğunun altında, müzik oynatıcısının yanında duran sesli okuma kartı.
struct ReadAloudPlayer: View {
    @ObservedObject private var reader = ReadAloud.shared
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        let theme = store.theme
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: reader.isPaused || reader.isPreparing ? "speaker.wave.2" : "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: !reader.isPaused && !reader.isPreparing)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(reader.title.isEmpty ? "Read aloud" : reader.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(status)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryForeground)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let tab = store.tabs.first(where: { $0.id == reader.tabID }) { store.select(tab) }
                }
                Button { reader.stop() } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18)
                }
                .buttonStyle(PressableStyle())
                .tooltip("Stop reading (⌥⌘R)")
            }
            HStack(spacing: 4) {
                control("backward.fill", help: "Previous paragraph") { reader.skip(-1) }
                control(reader.isPaused ? "play.fill" : "pause.fill", help: reader.isPaused ? "Resume" : "Pause") { reader.togglePause() }
                control("forward.fill", help: "Next paragraph") { reader.skip(1) }
                Spacer(minLength: 4)
                Button { reader.cycleRate() } label: {
                    Text(Self.rateLabel(reader.rate))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(theme.hoverFill, in: Capsule())
                        .contentTransition(.numericText())
                }
                .buttonStyle(PressableStyle())
                .tooltip("Reading speed")
            }
            .disabled(reader.isPreparing)
            ProgressView(value: reader.progress)
                .progressViewStyle(.linear)
                .tint(theme.accent)
                .animation(.easeOut(duration: 0.3), value: reader.progress)
        }
        .foregroundStyle(theme.foreground)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(theme.tileFill, in: RoundedRectangle(cornerRadius: Theme.rowRadius + 2, style: .continuous))
    }

    private var status: String {
        if reader.isPreparing { return "Preparing text…" }
        if reader.isPaused { return "Paused, \(reader.index + 1) of \(reader.paragraphs.count)" }
        return "Reading, \(reader.index + 1) of \(reader.paragraphs.count)"
    }

    static func rateLabel(_ rate: Double) -> String {
        (rate == rate.rounded() ? String(Int(rate)) : String(format: "%.2g", rate)) + "×"
    }

    private func control(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .tooltip(help)
    }
}
