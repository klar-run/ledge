import AppKit
import Testing
@testable import Ledge

@Suite struct DevToolsTests {
    @Test func formatsAndMinifiesJSON() throws {
        let pretty = try DevTool.formatJSON.apply(#"{"b":1,"a":{"url":"https://x.io/y"}}"#)
        #expect(pretty.contains("\n"))
        #expect(pretty.range(of: "\"a\"")!.lowerBound < pretty.range(of: "\"b\"")!.lowerBound)   // sorted keys
        #expect(pretty.contains("https://x.io/y"))                                                // no escaped slashes
        #expect(try DevTool.minifyJSON.apply(pretty) == #"{"a":{"url":"https://x.io/y"},"b":1}"#)
    }

    @Test func rejectsInvalidJSON() {
        #expect(throws: DevTool.Failure.self) { try DevTool.formatJSON.apply("{nope") }
        #expect(throws: DevTool.Failure.self) { try DevTool.formatJSON.apply("   ") }
    }

    @Test func base64RoundTripIncludingURLSafe() throws {
        #expect(try DevTool.base64Encode.apply("hello ledge") == "aGVsbG8gbGVkZ2U=")
        #expect(try DevTool.base64Decode.apply("aGVsbG8gbGVkZ2U=") == "hello ledge")
        #expect(try DevTool.base64Decode.apply("aGVsbG8gbGVkZ2U") == "hello ledge")      // no padding
        #expect(try DevTool.base64Decode.apply("Pz8_") == "???")                         // URL-safe alphabet
    }

    @Test func urlEncoding() throws {
        #expect(try DevTool.urlEncode.apply("a b&c=d/é") == "a%20b%26c%3Dd%2F%C3%A9")
        #expect(try DevTool.urlDecode.apply("a%20b+c") == "a b c")
    }

    @Test func decodesJWT() throws {
        // {"alg":"HS256","typ":"JWT"} . {"sub":"42","name":"Ada"} . signature
        let token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiI0MiIsIm5hbWUiOiJBZGEifQ.sig"
        let out = try DevTool.jwt.apply(token)
        #expect(out.contains("\"alg\" : \"HS256\""))
        #expect(out.contains("\"name\" : \"Ada\""))
        #expect(throws: DevTool.Failure.self) { try DevTool.jwt.apply("not-a-token") }
    }

    @Test func convertsTimestamps() throws {
        #expect(try DevTool.timestamp.apply("0") == "1970-01-01T00:00:00Z")
        #expect(try DevTool.timestamp.apply("1700000000") == "2023-11-14T22:13:20Z")
        #expect(try DevTool.timestamp.apply("1700000000000") == "2023-11-14T22:13:20Z")   // milliseconds
        #expect(try DevTool.timestamp.apply("2023-11-14T22:13:20Z") == "1700000000")
        let now = Date(timeIntervalSince1970: 1234)
        #expect(try DevTool.timestamp.apply("", now: now) == "1234")
        #expect(throws: DevTool.Failure.self) { try DevTool.timestamp.apply("lunch time") }
    }

    @Test func uuidAndHash() throws {
        let id = try DevTool.uuid.apply("")
        #expect(UUID(uuidString: id) != nil)
        #expect(id == id.lowercased())
        #expect(try DevTool.sha256.apply("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @MainActor
    @Test func serviceWritesTheResultToTheClipboard() {
        let pb = NSPasteboard(name: .init("ledge-tests-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let clipboard = ClipboardService(pasteboard: pb)
        let tools = DevToolsService()

        clipboard.copy(#"{"z":true}"#)
        let ok = tools.run(.base64Encode, clipboard: clipboard)
        #expect(ok.ok)
        #expect(clipboard.current == "eyJ6Ijp0cnVlfQ==")

        clipboard.copy("not json")
        let bad = tools.run(.formatJSON, clipboard: clipboard)
        #expect(!bad.ok)
        #expect(clipboard.current == "not json")          // a failed tool leaves the clipboard alone
        #expect(tools.last == bad)
    }
}

@Suite struct PreviewTextTests {
    /// Regression: multi-line clipboard text (formatted JSON) showed as just `"{...` in the AI tab.
    @Test func oneLineCollapsesWhitespace() {
        #expect("{\n  \"id\" : 42,\n  \"ok\" : true\n}".oneLine == "{ \"id\" : 42, \"ok\" : true }")
        #expect("  a\t\tb  ".oneLine == "a b")
    }
}
