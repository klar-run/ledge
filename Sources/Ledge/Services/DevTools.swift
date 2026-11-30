import CryptoKit
import Foundation

/// One-tap developer conversions on whatever is on the clipboard. Pure functions, so they're tested.
enum DevTool: String, CaseIterable, Identifiable {
    case formatJSON, minifyJSON, base64Encode, base64Decode, urlEncode, urlDecode, jwt, timestamp, uuid, sha256

    var id: String { rawValue }

    var label: String {
        switch self {
        case .formatJSON: "Format JSON"
        case .minifyJSON: "Minify"
        case .base64Encode: "Base64"
        case .base64Decode: "Unbase64"
        case .urlEncode: "URL encode"
        case .urlDecode: "URL decode"
        case .jwt: "Decode JWT"
        case .timestamp: "Timestamp"
        case .uuid: "New UUID"
        case .sha256: "SHA-256"
        }
    }

    var symbol: String {
        switch self {
        case .formatJSON: "curlybraces"
        case .minifyJSON: "arrow.down.right.and.arrow.up.left"
        case .base64Encode: "lock.doc"
        case .base64Decode: "lock.open"
        case .urlEncode: "link"
        case .urlDecode: "link.badge.plus"
        case .jwt: "key.horizontal"
        case .timestamp: "clock.arrow.2.circlepath"
        case .uuid: "number"
        case .sha256: "number.square"
        }
    }

    /// Tools that make something new instead of converting the clipboard.
    var needsInput: Bool { self != .uuid && self != .timestamp }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func apply(_ raw: String, now: Date = Date()) throws -> String {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if needsInput && input.isEmpty { throw Failure(message: "Clipboard is empty") }
        switch self {
        case .formatJSON: return try Self.json(input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        case .minifyJSON: return try Self.json(input, options: [.sortedKeys, .withoutEscapingSlashes])
        case .base64Encode: return Data(input.utf8).base64EncodedString()
        case .base64Decode:
            guard let data = Self.base64Data(input), let text = String(data: data, encoding: .utf8) else {
                throw Failure(message: "Not Base64 text")
            }
            return text
        case .urlEncode:
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input
        case .urlDecode:
            guard let s = input.replacingOccurrences(of: "+", with: " ").removingPercentEncoding else {
                throw Failure(message: "Not URL-encoded")
            }
            return s
        case .jwt:
            let parts = input.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2,
                  let header = Self.base64Data(String(parts[0])), let payload = Self.base64Data(String(parts[1])),
                  let h = String(data: header, encoding: .utf8), let p = String(data: payload, encoding: .utf8)
            else { throw Failure(message: "Not a JWT") }
            let opts: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return "// header\n\((try? Self.json(h, options: opts)) ?? h)\n// payload\n\((try? Self.json(p, options: opts)) ?? p)"
        case .timestamp: return try Self.convertTimestamp(input, now: now)
        case .uuid: return UUID().uuidString.lowercased()
        case .sha256: return SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }

    // MARK: Helpers

    private static func json(_ s: String, options: JSONSerialization.WritingOptions) throws -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8), options: [.fragmentsAllowed]),
              let out = try? JSONSerialization.data(withJSONObject: obj, options: options.union(.fragmentsAllowed)),
              let text = String(data: out, encoding: .utf8)
        else { throw Failure(message: "Not valid JSON") }
        return text
    }

    /// Accepts standard and URL-safe Base64, with or without padding.
    static func base64Data(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .filter { !$0.isWhitespace }
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    /// Unix seconds or milliseconds → ISO 8601 (UTC), an ISO 8601 date → Unix seconds,
    /// and anything else (or "now") → the current Unix time.
    static func convertTimestamp(_ s: String, now: Date) throws -> String {
        let iso = ISO8601DateFormatter()
        iso.timeZone = TimeZone(identifier: "UTC")
        if let n = Double(s), s.allSatisfy({ $0.isNumber || $0 == "." }) {
            let seconds = n > 100_000_000_000 ? n / 1000 : n          // 12+ digits: milliseconds
            return iso.string(from: Date(timeIntervalSince1970: seconds))
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) ?? fractional.date(from: s) {
            return String(Int(d.timeIntervalSince1970))
        }
        if s.isEmpty || s.lowercased() == "now" { return String(Int(now.timeIntervalSince1970)) }
        throw Failure(message: "Not a timestamp or ISO date")
    }
}

/// Runs a tool on the clipboard and puts the result back, remembering the outcome for the card.
@MainActor
final class DevToolsService: ObservableObject {
    struct Outcome: Equatable {
        let tool: DevTool
        let text: String       // the result, or the reason it failed
        let ok: Bool
    }

    @Published private(set) var last: Outcome?

    @discardableResult
    func run(_ tool: DevTool, clipboard: ClipboardService) -> Outcome {
        let outcome: Outcome
        do {
            let result = try tool.apply(clipboard.current ?? "")
            clipboard.copy(result)
            outcome = Outcome(tool: tool, text: result, ok: true)
        } catch {
            outcome = Outcome(tool: tool, text: error.localizedDescription, ok: false)
        }
        last = outcome
        return outcome
    }
}
