import SwiftUI

/// Sağdaki Mira AI paneli (⌘E). Web sayfası kartıyla aynı biçimde bir kart: sohbet ve tarayıcıyı kullanan ajan.
struct AIPanel: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var assistant = AIAssistant.shared
    @FocusState private var isComposerFocused: Bool

    var body: some View {
        let theme = store.theme
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        VStack(spacing: 0) {
            PanelHeader(onNewChat: { isComposerFocused = true })
            ModeSwitch(onChange: { isComposerFocused = true })
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

            ZStack {
                if assistant.items.isEmpty {
                    WelcomeView()
                        .id(assistant.mode)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
                } else {
                    ConversationView()
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
            .mask(
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.025),
                                       .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            )

            if let confirmation = assistant.confirmation {
                ConfirmationCard(confirmation: confirmation)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }

            Composer(isFocused: $isComposerFocused)
                .padding([.horizontal, .bottom], 12)
        }
        .environment(\.colorScheme, theme.isLight ? .light : .dark)
        .background(theme.isLight ? Color(white: 0.985) : Color(white: 0.12))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black.opacity(theme.isLight ? 0.08 : 0.3), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: assistant.items.isEmpty)
        .animation(.spring(response: 0.36, dampingFraction: 0.82), value: assistant.confirmation)
        .onAppear {
            Task { @MainActor in isComposerFocused = true }
            Task { await AISettings.shared.refresh() }
        }
    }
}

// MARK: - Başlık

private struct PanelHeader: View {
    let onNewChat: () -> Void
    @ObservedObject private var assistant = AIAssistant.shared

    var body: some View {
        HStack(spacing: 9) {
            AIOrb(size: 22, isActive: assistant.isBusy)
            Text("Mira AI")
                .font(.system(size: 14, weight: .semibold))
            ModelMenu()
            Spacer(minLength: 4)
            HeaderButton(systemName: "square.and.pencil", help: "New chat") {
                assistant.clear()
                onNewChat()
            }
            .disabled(assistant.items.isEmpty)
            HeaderButton(systemName: "xmark", help: "Close (⌘E)") { assistant.toggle() }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 50)
    }
}

private struct ModeSwitch: View {
    let onChange: () -> Void
    @ObservedObject private var assistant = AIAssistant.shared
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AIAssistant.Mode.allCases) { mode in
                let isSelected = assistant.mode == mode
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { assistant.mode = mode }
                    onChange()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.bounce, value: isSelected)
                        Text(mode.rawValue)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "mode", in: highlight)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(assistant.isBusy)
            }
        }
        .padding(3)
        .background(Capsule().fill(.primary.opacity(0.06)))
    }
}

// MARK: - Karşılama

private struct WelcomeView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var assistant = AIAssistant.shared
    @ViewState private var appeared = false

    private var suggestions: [(icon: String, text: String)] {
        switch assistant.mode {
        case .chat:
            store.selectedTab?.displayURL != nil
                ? [("text.alignleft", "Summarize this page"),
                   ("list.bullet.rectangle", "List the key points"),
                   ("graduationcap", "Explain this page simply"),
                   ("questionmark.bubble", "What should I pay most attention to here?")]
                : [("lightbulb", "Tell me something interesting"),
                   ("envelope", "Draft a short, polite email"),
                   ("checklist", "Make a to-do list for today")]
        case .agent:
            [("play.rectangle.fill", "Play lofi music on YouTube"),
             ("book.closed", "Find the population of Tokyo on Wikipedia"),
             ("newspaper", "List the top 3 stories on Hacker News"),
             ("cart", "Find the cheapest wireless earbuds on Amazon")]
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                AIOrb(size: 64, isActive: false)
                    .padding(.top, 34)
                    .scaleEffect(appeared ? 1 : 0.7)
                    .opacity(appeared ? 1 : 0)

                Text(assistant.mode == .chat ? "Hi, I'm Mira" : "Tell me the task and I'll do it")
                    .font(.system(size: 19, weight: .semibold))
                    .padding(.top, 16)
                Text(assistant.mode == .chat
                     ? "I can summarize the open page, answer your questions and write text."
                     : "I open pages, search, click and tell you the result. I ask you before steps like buying or sending.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 6)

                if assistant.mode == .chat, let tab = store.selectedTab, tab.displayURL != nil {
                    PageCard(tab: tab)
                        .padding(.top, 18)
                }

                VStack(spacing: 6) {
                    ForEach(Array(suggestions.enumerated()), id: \.element.text) { index, suggestion in
                        SuggestionRow(icon: suggestion.icon, text: suggestion.text) { assistant.send(suggestion.text) }
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 10)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.08 + Double(index) * 0.05), value: appeared)
                    }
                }
                .padding(.top, 18)

                Label("Runs on this Mac; nothing is sent to the internet", systemImage: "lock.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.never)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { appeared = true }
        }
    }
}

private struct PageCard: View {
    @ObservedObject var tab: BrowserTab
    @ObservedObject private var assistant = AIAssistant.shared

    var body: some View {
        HStack(spacing: 10) {
            FaviconView(tab: tab, size: 16)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(tab.displayURL?.host()?.replacingOccurrences(of: "www.", with: "") ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: $assistant.includesPage)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .tooltip("Include page content with your questions")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.07)))
    }
}

private struct SuggestionRow: View {
    let icon: String
    let text: String
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.miraRose)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(isHovering ? 0.09 : 0.05)))
                Text(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .opacity(isHovering ? 1 : 0)
                    .offset(x: isHovering ? 0 : -4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.primary.opacity(isHovering ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering } }
    }
}

// MARK: - Konuşma

private struct ConversationView: View {
    @ObservedObject private var assistant = AIAssistant.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(assistant.items) { item in
                        MessageView(item: item, isLast: item.id == assistant.items.last?.id)
                            .equatable()
                            .id(item.id)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 12)).combined(with: .scale(scale: 0.97, anchor: item.role == .user ? .bottomTrailing : .bottomLeading)),
                                removal: .opacity))
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.automatic)
            .onChange(of: assistant.items.count) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            // Akış sırasında animasyonsuz kaydırılır (her güncellemede animasyon kasma yapar).
            .onChange(of: assistant.items.last?.text.count) { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: assistant.items.last?.steps.count) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}

private struct MessageView: View, Equatable {
    let item: AIAssistant.Item
    let isLast: Bool

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.item == rhs.item && lhs.isLast == rhs.isLast }

    var body: some View {
        switch item.role {
        case .user:
            UserBubble(item: item)
        case .assistant:
            AssistantMessage(item: item, isLast: isLast)
        case .agent:
            VStack(alignment: .leading, spacing: 10) {
                if !item.steps.isEmpty {
                    AgentTimeline(steps: item.steps, isRunning: item.isStreaming)
                }
                if !item.text.isEmpty {
                    AssistantMessage(item: item, isLast: isLast)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                } else if item.steps.isEmpty {
                    AssistantMessage(item: item, isLast: isLast)
                }
            }
        }
    }
}

private struct UserBubble: View {
    let item: AIAssistant.Item

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if let context = item.context {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text").font(.system(size: 9))
                    Text(context).lineLimit(1)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }
            Text(item.text)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .textSelection(.enabled)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 5, topTrailingRadius: 16, style: .continuous)
                        .fill(Theme.miraRose)
                )
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 36)
    }
}

private struct AssistantMessage: View {
    let item: AIAssistant.Item
    let isLast: Bool
    @ViewState private var isHovering = false
    @ViewState private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AIOrb(size: 20, isActive: item.isStreaming && item.role == .assistant)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 6) {
                if item.isError {
                    ErrorCard(text: item.text, showsSettings: item.steps.isEmpty)
                } else if item.text.isEmpty {
                    TypingDots().padding(.top, 6)
                } else {
                    MarkdownText(text: item.text)
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !item.isStreaming {
                        HStack(spacing: 2) {
                            MiniAction(systemName: copied ? "checkmark" : "doc.on.doc", help: "Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.text, forType: .string)
                                withAnimation(.snappy) { copied = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(.snappy) { copied = false } }
                            }
                        }
                        .opacity(isHovering || isLast ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: isHovering)
                    }
                }
            }
        }
        .onHover { isHovering = $0 }
    }
}

private struct ErrorCard: View {
    let text: String
    let showsSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .padding(.top, 1)
                Text(text)
                    .font(.system(size: 12.5))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsSettings {
                Button("AI Settings…") { AISettings.openSettings() }
                    .controlSize(.small)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.2)))
    }
}

private struct AgentTimeline: View {
    let steps: [AIAssistant.AgentStep]
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "cursorarrow.click.2")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(isRunning ? "Working" : "\(steps.count) steps")
                    .font(.system(size: 11, weight: .semibold))
                if isRunning {
                    ShimmerBar().frame(width: 40, height: 3)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.bottom, 10)

            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 0) {
                        StepBadge(step: step)
                        if index < steps.count - 1 {
                            Rectangle()
                                .fill(.primary.opacity(0.1))
                                .frame(width: 1.5)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(step.state == .running ? .secondary : .primary)
                            .lineLimit(2)
                        if let detail = step.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.top, 3)
                    .padding(.bottom, index < steps.count - 1 ? 12 : 0)
                    Spacer(minLength: 0)
                }
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: -8)), removal: .opacity))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.07)))
    }
}

private struct StepBadge: View {
    let step: AIAssistant.AgentStep

    var body: some View {
        ZStack {
            Circle()
                .fill(step.state == .failed ? Color.orange.opacity(0.15) : Color.primary.opacity(0.07))
                .frame(width: 22, height: 22)
            switch step.state {
            case .running:
                ProgressView().controlSize(.mini)
            case .done:
                Image(systemName: step.icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .transition(.scale.combined(with: .opacity))
            case .failed:
                Image(systemName: "exclamationmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.orange)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: step.state)
    }
}

/// Modelin markdown yanıtı: başlıklar kalın, listeler madde işaretli, satır içi biçimler korunur.
private struct MarkdownText: View {
    let text: String

    var body: some View {
        Text(Self.render(text))
            // Yanıt sayfadaki yazıdan etkilenebilir: bağlantılar yalnızca web adresi olabilir ve Mira'da açılır.
            .environment(\.openURL, OpenURLAction { url in
                guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return .discarded }
                AIAssistant.shared.store?.openTab(url: url)
                return .handled
            })
    }

    static func render(_ text: String) -> AttributedString {
        var lines: [String] = []
        var inCode = false
        for raw in text.components(separatedBy: "\n") {
            var line = raw
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inCode.toggle(); continue }
            if inCode { lines.append("`" + line + "`"); continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let title = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                line = title.isEmpty ? "" : "**\(title)**"
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                let indent = line.prefix { $0 == " " }.count >= 2 ? "    " : ""
                line = indent + "•  " + trimmed.dropFirst(2)
            }
            lines.append(line)
        }
        let source = lines.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    }
}

// MARK: - Yazma alanı

private struct Composer: View {
    var isFocused: FocusState<Bool>.Binding
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var assistant = AIAssistant.shared

    private var canSend: Bool { !assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            TextField("", text: $assistant.draft, axis: .vertical)
                .placeholder(assistant.mode == .chat ? "Ask Mira…" : "What should I do?", isShown: assistant.draft.isEmpty)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .lineLimit(1...8)
                .focused(isFocused)
                .onSubmit { assistant.send() }
                .disabled(assistant.confirmation != nil)
                .padding(.top, 11)
                .padding(.horizontal, 14)

            HStack(spacing: 6) {
                contextChip
                Spacer(minLength: 4)
                SendButton(isBusy: assistant.isBusy, isEnabled: canSend) {
                    if assistant.isBusy { assistant.stop() } else { assistant.send() }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
        .overlay {
            if assistant.isBusy {
                AnimatedBorder(cornerRadius: 18, lineWidth: 1.5)
                    .transition(.opacity)
            } else {
                shape.strokeBorder(isFocused.wrappedValue ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.1),
                                   lineWidth: isFocused.wrappedValue ? 1.5 : 1)
            }
        }
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        .animation(.easeOut(duration: 0.18), value: isFocused.wrappedValue)
        .animation(.easeInOut(duration: 0.3), value: assistant.isBusy)
    }

    @ViewBuilder
    private var contextChip: some View {
        if assistant.mode == .chat, let tab = store.selectedTab, tab.displayURL != nil {
            Button {
                withAnimation(.snappy(duration: 0.2)) { assistant.includesPage.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: assistant.includesPage ? "doc.text.fill" : "doc.text")
                        .font(.system(size: 9.5))
                    Text(assistant.includesPage ? "This page" : "No page")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(assistant.includesPage ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06)))
                .foregroundStyle(assistant.includesPage ? Color.accentColor : Color.secondary)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .tooltip(assistant.includesPage ? "Page content is included with your question. Click to remove it." : "Click to include page content.")
        } else if assistant.mode == .agent {
            HStack(spacing: 5) {
                Image(systemName: "hand.raised").font(.system(size: 9.5))
                Text("Asks before risky steps").font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .foregroundStyle(.secondary)
        }
    }
}

private struct SendButton: View {
    let isBusy: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isBusy ? AnyShapeStyle(Color.primary.opacity(0.85))
                          : isEnabled ? AnyShapeStyle(Theme.miraRose)
                          : AnyShapeStyle(Color.primary.opacity(0.1)))
                Image(systemName: isBusy ? "stop.fill" : "arrow.up")
                    .font(.system(size: isBusy ? 9.5 : 12, weight: .bold))
                    .foregroundStyle(isBusy ? Color(nsColor: .controlBackgroundColor) : isEnabled ? .white : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!isBusy && !isEnabled)
        .tooltip(isBusy ? "Stop" : "Send (↵)")
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isBusy)
        .animation(.easeOut(duration: 0.15), value: isEnabled)
    }
}

// MARK: - İzin kartı

private struct ConfirmationCard: View {
    let confirmation: AIAssistant.Confirmation

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.orange.gradient))
                    .symbolEffect(.wiggle, options: .repeat(2))
                VStack(alignment: .leading, spacing: 3) {
                    Text(confirmation.title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(confirmation.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                GlassActionButton(title: "Stop", fullWidth: true) { AIAssistant.shared.resolveConfirmation(false) }
                GlassActionButton(title: "Allow", prominent: true, tint: .orange, fullWidth: true) {
                    AIAssistant.shared.resolveConfirmation(true)
                }
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.orange.opacity(0.3)))
    }
}

// MARK: - Model menüsü

private struct ModelMenu: View {
    @ObservedObject private var settings = AISettings.shared

    var body: some View {
        Menu {
            Section("Apple Intelligence") {
                Toggle(isOn: binding(.apple, model: nil)) { Text("On-device model") }
                    .disabled(!settings.appleStatus.isAvailable)
            }
            Section("Ollama") {
                if settings.ollamaModels.isEmpty {
                    Text(settings.ollamaState == .running ? "No model (ollama pull)" : "Ollama isn't running")
                }
                ForEach(settings.ollamaModels, id: \.self) { model in
                    Toggle(model, isOn: binding(.ollama, model: model))
                }
            }
            Section("LM Studio") {
                if settings.openAIModels.isEmpty {
                    Text(settings.openAIState == .running ? "No models installed" : "Server isn't running")
                }
                ForEach(settings.openAIModels, id: \.self) { model in
                    Toggle(model, isOn: binding(.openAI, model: model))
                }
            }
            Divider()
            Button("Refresh Models") { Task { await settings.refresh() } }
            Button("AI Settings…") { AISettings.openSettings() }
        } label: {
            HStack(spacing: 3) {
                Text(settings.modelLabel)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .frame(maxWidth: 140)
            .background(Capsule().fill(.primary.opacity(0.06)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("Choose model")
    }

    private func binding(_ provider: AIProviderKind, model: String?) -> Binding<Bool> {
        Binding {
            guard settings.provider == provider else { return false }
            switch provider {
            case .apple: return true
            case .ollama: return settings.ollamaModel == model
            case .openAI: return settings.openAIModel == model
            }
        } set: { _ in
            settings.provider = provider
            if let model {
                if provider == .ollama { settings.ollamaModel = model } else { settings.openAIModel = model }
            }
        }
    }
}

// MARK: - Küçük parçalar

private struct HeaderButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.primary.opacity(isHovering && isEnabled ? 0.07 : 0)))
                .contentShape(Circle())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressableStyle())
        .tooltip(help)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering } }
    }
}

private struct MiniAction: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(isHovering ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .onHover { isHovering = $0 }
    }
}

private struct TypingDots: View {
    @ViewState private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(.secondary)
                    .frame(width: 6, height: 6)
                    .scaleEffect(animating ? 1 : 0.55)
                    .opacity(animating ? 1 : 0.35)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(index) * 0.16), value: animating)
            }
        }
        .onAppear { animating = true }
    }
}

private struct ShimmerBar: View {
    @ViewState private var phase = false

    var body: some View {
        Capsule()
            .fill(.primary.opacity(0.1))
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Theme.miraRose)
                    .frame(width: 16)
                    .offset(x: phase ? 24 : 0)
                    .animation(.easeInOut(duration: 0.8).repeatForever(), value: phase)
            }
            .clipShape(Capsule())
            .onAppear { phase = true }
    }
}

/// Mira AI'ın simgesi: logodaki yıldız ve eğik yörüngesi. Çalışırken yörünge döner ve yıldız nabız gibi atar.
struct AIOrb: View {
    let size: CGFloat
    var isActive = false
    @ViewState private var rotating = false
    @ViewState private var pulsing = false

    var body: some View {
        let orbit = Ellipse().size(width: size, height: size * 0.36).offset(y: size * 0.32)
        let ring = max(1.4, size * 0.055)
        let sphere = size * (size < 30 ? 0.64 : 0.56)
        ZStack {
            // Yörüngenin arka yarısı yıldızın arkasında soluk, ön yarısı önünde tam renkli.
            orbit.trim(from: 0.5, to: 1)
                .stroke(Theme.miraViolet.opacity(0.45), style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                .rotationEffect(.degrees(rotating ? -18 + 360 : -18))
            Circle()
                .fill(LinearGradient(colors: [Theme.miraPeach, Theme.miraRose], startPoint: .top, endPoint: .bottom))
                .frame(width: sphere, height: sphere)
                .scaleEffect(pulsing ? 1.08 : 1)
            orbit.trim(from: 0, to: 0.5)
                .stroke(Theme.miraViolet, style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                .rotationEffect(.degrees(rotating ? -18 + 360 : -18))
        }
        .frame(width: size, height: size)
        // Sürekli dönen yalnızca çalışan simgeler; sohbetteki ve karşılamadaki simgeler durağandır.
        .onChange(of: isActive, initial: true) {
            if isActive, !rotating {
                withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { rotating = true }
            } else if !isActive, rotating {
                withAnimation(.easeOut(duration: 0.4)) { rotating = false }
            }
            if isActive {
                withAnimation(.easeInOut(duration: 0.7).repeatForever()) { pulsing = true }
            } else {
                withAnimation(.easeOut(duration: 0.3)) { pulsing = false }
            }
        }
    }
}

/// Dönen renkli kenarlık; her karede yeniden çizim yerine tek bir döndürme animasyonuyla çalışır.
private struct AnimatedBorder: View {
    let cornerRadius: CGFloat
    let lineWidth: CGFloat
    @ViewState private var rotating = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let side = hypot(proxy.size.width, proxy.size.height)
            AngularGradient(colors: [Theme.miraRose.opacity(0), Theme.miraRose.opacity(0), Theme.miraRose, Theme.miraPeach, Theme.miraRose.opacity(0)],
                            center: .center)
                .frame(width: side, height: side)
                .rotationEffect(.degrees(rotating ? 360 : 0))
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .mask(shape.strokeBorder(lineWidth: lineWidth))
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) { rotating = true }
        }
    }
}

// MARK: - Kenar çubuğu düğmesi

/// Kenar çubuğunun altındaki Mira AI düğmesi: panel kapalıyken de yapay zekâya tek tıkla ulaşılır.
struct AISidebarButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var presence = AIPresence.shared
    @ViewState private var isHovered = false

    var body: some View {
        let theme = store.theme
        Button { AIAssistant.shared.toggle() } label: {
            ZStack {
                if presence.isWorking {
                    AIOrb(size: 18, isActive: true)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    AIOrb(size: 17)
                        .saturation(isHovered || presence.isVisible ? 1 : 0.85)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isHovered || presence.isVisible ? theme.hoverFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(theme.foreground.opacity(0.78))
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .tooltip("Mira AI (⌘E)")
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: presence.isWorking)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: presence.isVisible)
    }
}

// MARK: - Ajan çalışırken sayfanın çevresi

/// Ajanın çalıştığı sekmenin çevresinde dönen renkli ışık ve altta durdurma hapı.
/// Bulanıklık yok; ışık tek bir döndürme animasyonuyla çizilir, sayfa kaydırılırken bile akıcı kalır.
struct AgentGlow: View {
    @ObservedObject private var presence = AIPresence.shared
    @ViewState private var rotating = false
    @ViewState private var appeared = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        ZStack(alignment: .bottom) {
            GeometryReader { proxy in
                let side = hypot(proxy.size.width, proxy.size.height)
                // Tek renkli bir ışık kenar boyunca dolaşır; altında soluk sabit bir çizgi kalır.
                AngularGradient(colors: [Theme.miraRose.opacity(0.18), Theme.miraRose.opacity(0.18), Theme.miraRose, Theme.miraPeach, Theme.miraRose.opacity(0.18)],
                                center: .center)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(rotating ? 360 : 0))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .mask {
                ZStack {
                    shape.strokeBorder(lineWidth: 2.5)
                    shape.strokeBorder(lineWidth: 9).opacity(0.28)
                    shape.strokeBorder(lineWidth: 18).opacity(0.1)
                }
            }
            .allowsHitTesting(false)

            HStack(spacing: 9) {
                AIOrb(size: 18, isActive: true)
                Text(presence.isWaitingForPermission ? "Mira is waiting for your permission" : "Mira is working in this tab")
                    .font(.system(size: 12, weight: .medium))
                    .contentTransition(.opacity)
                Button {
                    AIAssistant.shared.stop()
                } label: {
                    Text("Stop")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Capsule().fill(.primary.opacity(0.1)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .frame(height: 36)
            .glassCapsule()
            .padding(.bottom, 18)
            .offset(y: appeared ? 0 : 30)
            .opacity(appeared ? 1 : 0)
        }
        .onAppear {
            withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) { rotating = true }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8).delay(0.1)) { appeared = true }
        }
    }
}
