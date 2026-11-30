import AppKit
import FoundationModels

struct ChatTurn: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    var role: Role
    var text: String
    /// Claude API only: the assistant's raw content blocks (thinking + text), sent back unchanged
    /// on the next request so the conversation history stays intact.
    var apiContent: Data?
}

enum AIEvent {
    case text(String)        // cumulative text so far
    case done(Data?)         // finished; raw content blocks when the backend has them
}

struct AIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

protocol AIBackend {
    func stream(system: String, turns: [ChatTurn]) -> AsyncThrowingStream<AIEvent, Error>
}

/// One-tap actions on whatever is on the clipboard.
enum QuickAction: String, CaseIterable, Identifiable {
    case summarize, fix, translate, explain, reply
    var id: String { rawValue }
    var label: String {
        switch self {
        case .summarize: "Summarize"
        case .fix: "Fix writing"
        case .translate: "To English"
        case .explain: "Explain"
        case .reply: "Draft reply"
        }
    }
    var symbol: String {
        switch self {
        case .summarize: "text.badge.minus"
        case .fix: "checkmark.circle"
        case .translate: "globe"
        case .explain: "lightbulb"
        case .reply: "arrowshape.turn.up.left"
        }
    }
    func prompt(_ clip: String) -> String {
        switch self {
        case .summarize: "Summarize this in at most 3 short bullet points:\n\n\(clip)"
        case .fix: "Fix the grammar, spelling and clarity. Reply with only the corrected text:\n\n\(clip)"
        case .translate: "Translate to English. Reply with only the translation:\n\n\(clip)"
        case .explain: "Explain this briefly and plainly:\n\n\(clip)"
        case .reply: "Draft a short, friendly reply to this message. Reply with only the draft:\n\n\(clip)"
        }
    }
}

@MainActor
final class AIService: ObservableObject {
    @Published var input = ""
    @Published private(set) var turns: [ChatTurn] = []
    @Published private(set) var isRunning = false
    @Published private(set) var error: String?
    @Published var apiKey: String { didSet { Keychain.write(apiKey, "anthropic-api-key") } }

    var onFinish: ((String) -> Void)?
    var onRunningChange: (() -> Void)?

    private let settings: AppSettings
    private var task: Task<Void, Never>?

    static let system = """
    You are the assistant inside Ledge, a small panel that drops down from the Mac's notch. \
    Be concise: short paragraphs or a few bullets, under about 150 words unless the user asks for more. \
    Use Markdown sparingly (bold, inline code, simple lists). When asked to rewrite or translate, return only the result.
    """

    init(settings: AppSettings) {
        self.settings = settings
        apiKey = Keychain.read("anthropic-api-key") ?? ""
    }

    var lastAnswer: String? { turns.last(where: { $0.role == .assistant && !$0.text.isEmpty })?.text }

    /// Human-readable readiness of the selected backend ("nil" = ready).
    var backendProblem: String? {
        switch settings.aiBackend {
        case .claudeCode:
            return ClaudeCodeBackend.locate(custom: settings.claudePath) == nil
                ? "Claude Code not found. Install it or set its path in Settings." : nil
        case .claudeAPI:
            return apiKey.isEmpty ? "Add an Anthropic API key in Settings." : nil
        case .onDevice:
            if #available(macOS 26.0, *) { return OnDeviceBackend.problem }
            return "On-device AI needs macOS 26 or later."
        }
    }

    func send(_ override: String? = nil) {
        let text = (override ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning else { return }
        if let problem = backendProblem { error = problem; return }
        let backend = makeBackend()
        input = ""
        error = nil
        turns.append(ChatTurn(role: .user, text: text))
        let history = turns
        turns.append(ChatTurn(role: .assistant, text: ""))
        let index = turns.count - 1
        isRunning = true
        onRunningChange?()

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                for try await event in backend.stream(system: Self.system, turns: history) {
                    guard self.turns.indices.contains(index) else { break }
                    switch event {
                    case .text(let t): self.turns[index].text = t
                    case .done(let raw): self.turns[index].apiContent = raw
                    }
                }
                if self.turns.indices.contains(index) { self.onFinish?(self.turns[index].text) }
            } catch {
                if !(error is CancellationError) { self.error = error.localizedDescription }
                if self.turns.indices.contains(index), self.turns[index].text.isEmpty {
                    self.turns.remove(at: index)
                    self.turns.removeLast()          // drop the unanswered prompt too
                }
            }
            self.isRunning = false
            self.onRunningChange?()
        }
    }

    func run(_ action: QuickAction, on clip: String) { send(action.prompt(clip)) }

    func stop() { task?.cancel() }

    func reset() {
        stop()
        turns.removeAll()
        error = nil
    }

    private func makeBackend() -> AIBackend {
        switch settings.aiBackend {
        case .claudeCode:
            return ClaudeCodeBackend(executable: ClaudeCodeBackend.locate(custom: settings.claudePath)!)
        case .claudeAPI:
            return ClaudeAPIBackend(apiKey: apiKey)
        case .onDevice:
            if #available(macOS 26.0, *) { return OnDeviceBackend() }
            return ClaudeAPIBackend(apiKey: apiKey)   // unreachable: backendProblem blocks this
        }
    }
}

/// Plain-text transcript for backends that take a single prompt.
private func transcript(_ turns: [ChatTurn]) -> String {
    guard turns.count > 1 else { return turns.last?.text ?? "" }
    let history = turns.dropLast().map { ($0.role == .user ? "User: " : "Assistant: ") + $0.text }
    return "Conversation so far:\n" + history.joined(separator: "\n\n") + "\n\nUser: " + (turns.last?.text ?? "")
}

// MARK: - Claude API (raw HTTP + SSE: there is no official Swift SDK)

struct ClaudeAPIBackend: AIBackend {
    let apiKey: String
    static let model = "claude-opus-5-5"

    func stream(system: String, turns: [ChatTurn]) -> AsyncThrowingStream<AIEvent, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                do {
                    var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "content-type")
                    req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                    req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
                    // Server-side refusal fallback: if the model declines, the API reruns on a fallback model.
                    req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")

                    let messages: [[String: Any]] = turns.map { turn in
                        if turn.role == .assistant, let raw = turn.apiContent,
                           let blocks = try? JSONSerialization.jsonObject(with: raw) {
                            return ["role": "assistant", "content": blocks]
                        }
                        return ["role": turn.role == .user ? "user" : "assistant", "content": turn.text]
                    }
                    let body: [String: Any] = [
                        "model": Self.model,
                        "max_tokens": 64000,
                        "stream": true,
                        "system": system,
                        "output_config": ["effort": "low"],   // quick chat: low effort keeps it snappy
                        "fallbacks": "default",
                        "messages": messages,
                    ]
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status != 200 {
                        var raw = ""
                        for try await line in bytes.lines { raw += line }
                        throw AIError(message: Self.apiError(raw) ?? "Claude API error (HTTP \(status))")
                    }

                    var text = ""
                    var blocks: [Int: [String: Any]] = [:]
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let json = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { continue }
                        let index = obj["index"] as? Int ?? 0
                        switch obj["type"] as? String {
                        case "content_block_start":
                            blocks[index] = obj["content_block"] as? [String: Any] ?? [:]
                        case "content_block_delta":
                            guard let d = obj["delta"] as? [String: Any] else { break }
                            var block = blocks[index] ?? ["type": "text", "text": ""]
                            switch d["type"] as? String {
                            case "text_delta":
                                let t = d["text"] as? String ?? ""
                                text += t
                                block["text"] = (block["text"] as? String ?? "") + t
                                cont.yield(.text(text))
                            case "thinking_delta":
                                block["thinking"] = (block["thinking"] as? String ?? "") + (d["thinking"] as? String ?? "")
                            case "signature_delta":
                                block["signature"] = d["signature"]
                            default: break
                            }
                            blocks[index] = block
                        case "message_delta":
                            if let d = obj["delta"] as? [String: Any], d["stop_reason"] as? String == "refusal" {
                                throw AIError(message: "Claude declined this request.")
                            }
                        case "error":
                            throw AIError(message: Self.apiError(json) ?? "Stream error")
                        default: break
                        }
                    }
                    let ordered = blocks.keys.sorted().compactMap { blocks[$0] }
                    cont.yield(.done(try? JSONSerialization.data(withJSONObject: ordered)))
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    private static func apiError(_ raw: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let err = obj["error"] as? [String: Any] else { return nil }
        return err["message"] as? String
    }
}

// MARK: - Claude Code CLI (uses your existing Claude login; no API key)

struct ClaudeCodeBackend: AIBackend {
    let executable: URL

    static func locate(custom: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [custom, "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude",
                          "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
        return candidates
            .map { ($0 as NSString).expandingTildeInPath }
            .first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
            .map(URL.init(fileURLWithPath:))
    }

    func stream(system: String, turns: [ChatTurn]) -> AsyncThrowingStream<AIEvent, Error> {
        AsyncThrowingStream { cont in
            let process = Process()
            process.executableURL = executable
            process.arguments = ["-p", "--output-format", "stream-json", "--verbose",
                                 "--include-partial-messages", "--tools", "",
                                 "--no-session-persistence", "--effort", "low",
                                 "--system-prompt", system]
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            process.environment = env
            process.currentDirectoryURL = FileManager.default.temporaryDirectory
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            let prompt = transcript(turns)

            let task = Task.detached {
                do {
                    try process.run()
                    stdin.fileHandleForWriting.write(Data(prompt.utf8))
                    try? stdin.fileHandleForWriting.close()

                    var text = ""
                    var failure: String?
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                        if obj["type"] as? String == "stream_event",
                           let ev = obj["event"] as? [String: Any], ev["type"] as? String == "content_block_delta",
                           let d = ev["delta"] as? [String: Any], d["type"] as? String == "text_delta",
                           let t = d["text"] as? String {
                            text += t
                            cont.yield(.text(text))
                        } else if obj["type"] as? String == "result" {
                            if obj["is_error"] as? Bool == true { failure = obj["result"] as? String ?? "Claude Code failed" }
                            else if text.isEmpty, let r = obj["result"] as? String { text = r; cont.yield(.text(r)) }
                        }
                    }
                    process.waitUntilExit()
                    if let failure { throw AIError(message: failure) }
                    if text.isEmpty {
                        let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        throw AIError(message: err.isEmpty ? "Claude Code returned nothing (exit \(process.terminationStatus))" : err)
                    }
                    cont.yield(.done(nil))
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in
                if process.isRunning { process.terminate() }
                task.cancel()
            }
        }
    }
}

// MARK: - Apple on-device model (macOS 26+, Apple Intelligence enabled)

@available(macOS 26.0, *)
struct OnDeviceBackend: AIBackend {
    static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "This Mac doesn't support Apple Intelligence."
            case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in System Settings."
            case .modelNotReady: return "Apple's model is still downloading. Try again later."
            @unknown default: return "On-device model unavailable."
            }
        }
    }

    func stream(system: String, turns: [ChatTurn]) -> AsyncThrowingStream<AIEvent, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                do {
                    let session = LanguageModelSession(instructions: system)
                    for try await snapshot in session.streamResponse(to: transcript(turns)) {
                        cont.yield(.text(snapshot.content))
                    }
                    cont.yield(.done(nil))
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }
}
