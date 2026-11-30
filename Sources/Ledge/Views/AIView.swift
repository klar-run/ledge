import SwiftUI

/// The AI tab: clipboard quick actions, the conversation, and a prompt field.
struct AIView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var ai: AIService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            quickActions
            conversation
            if let error = ai.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            inputRow
        }
        .padding(.horizontal, model.contentInset)
        .padding(.top, 8)
        .padding(.bottom, model.edge)
        .onAppear { focusSoon() }
        .onChange(of: model.aiFocusToken) { focusSoon() }
        .animation(.snappy, value: ai.error)
    }

    private var clip: String? {
        guard let c = clipboard.current?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { return nil }
        return c
    }

    private var quickActions: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.4))
            Text(clip.map { c in let flat = c.oneLine; return "“\(flat.prefix(40))\(flat.count > 40 ? "…" : "")”" } ?? "Clipboard is empty")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                .layoutPriority(-1)
            Spacer(minLength: 4)
            ForEach(QuickAction.allCases) { action in
                Chip(label: action.label, symbol: action.symbol) {
                    if let clip { ai.run(action, on: clip) }
                }
                .disabled(clip == nil || ai.isRunning)
                .opacity(clip == nil ? 0.4 : 1)
            }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if ai.turns.isEmpty {
                        emptyState
                    }
                    ForEach(ai.turns) { turn in
                        TurnView(turn: turn, isLast: turn.id == ai.turns.last?.id, running: ai.isRunning) {
                            clipboard.copy(turn.text)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)
            .onChange(of: ai.turns.last?.text) {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        .padding(12)
        .background(CardSurface(tint: palette.tint(.ai)))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Ask anything", systemImage: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: Palette.intelligence, startPoint: .leading, endPoint: .trailing))
            Text("Or copy some text and tap an action above. Answers stream in here, and if you close the island, it lets you know when the answer is ready.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
            if let problem = ai.backendProblem {
                Label(problem, systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(.orange.opacity(0.9))
                    .padding(.top, 4)
            }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(AIBackendKind.allCases) { kind in
                    Button { settings.aiBackend = kind } label: {
                        if kind == settings.aiBackend { Label(kind.label, systemImage: "checkmark") } else { Text(kind.label) }
                    }
                }
            } label: {
                Text(settings.aiBackend.label).font(.system(size: 10, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(.white.opacity(0.6))

            TextField("Ask \(settings.aiBackend == .onDevice ? "the on-device model" : "Claude")…", text: $ai.input)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onSubmit { ai.send() }

            if !ai.turns.isEmpty && !ai.isRunning {
                IconButton(symbol: "plus", size: 26, help: "New chat") { ai.reset(); focusSoon() }
            }
            IconButton(symbol: ai.isRunning ? "stop.fill" : "arrow.up", size: 30, tint: palette.accent, fill: palette.accentGradient,
                       help: ai.isRunning ? "Stop" : "Send") {
                ai.isRunning ? ai.stop() : ai.send()
            }
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(height: 40)
        .background(Capsule().fill(.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(focused ? AnyShapeStyle(palette.accentGradient) : AnyShapeStyle(.white.opacity(0.08)), lineWidth: focused ? 1.4 : 1))
        .shadow(color: palette.accent.opacity(focused ? 0.35 : 0), radius: 10)
        .animation(.snappy, value: focused)
    }

    private func focusSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            focused = true
        }
    }
}

private struct TurnView: View {
    let turn: ChatTurn
    let isLast: Bool
    let running: Bool
    let copy: () -> Void
    @State private var copied = false

    var body: some View {
        switch turn.role {
        case .user:
            Text(turn.text)
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(4)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.1)))
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if turn.text.isEmpty {
                    HStack(spacing: 8) {
                        PulseDots(color: Palette.intelligence[1])
                        Text("Thinking").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    }
                } else {
                    Text(markdown(turn.text))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if isLast && !running && !turn.text.isEmpty {
                    Button {
                        copy()
                        withAnimation(.snappy) { copied = true }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(copied ? .green : .white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}
