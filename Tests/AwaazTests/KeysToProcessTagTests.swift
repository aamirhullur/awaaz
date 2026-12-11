import Foundation
import Testing

// ADR 0013 D158
@Suite(.scan) nonisolated struct KeysToProcessTagTests {
    static func untagged(in text: String) -> [String] {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        var found: [String] = []
        for test in code.matches(of: SourceScan.regex(#"@Test\b[\s\S]*?\bfunc\s+(\w+)[^{]*\{"#)) {
            let open = code.utf8.distance(from: code.startIndex, to: test.range.upperBound) - 1
            let close = IdleFreeTests.closing(bytes, from: open)
            let body = String(decoding: bytes[open...close], as: UTF8.self)
            guard body.contains(SourceScan.regex(#"\bkeysToProcess\s*\("#)) else { continue }
            let declaration = code[test.range].prefix { $0 != "{" }
            if !declaration.contains(SourceScan.regex(#"\.keysToProcess\b"#)) {
                found.append(test.output[1].substring.map(String.init) ?? "")
            }
        }
        return found
    }

    @Test func aTestThatPostsKeysWithoutTheTagIsFound() {
        let code = """
            @Test(.tags(.keysToProcess)) func tagged() async throws {
                try await app.keysToProcess([53], expecting: "Escape") { true }
            }
            @Test func untagged() async throws {
                try await withApp { app in
                    try await app.keysToProcess([53], expecting: "Escape") { true }
                }
            }
            @Test func pressesOnly() async throws {
                try await app.press(.button("Mark"))
                // app.keysToProcess([53])
            }
            """
        #expect(Self.untagged(in: code) == ["untagged"])
    }

    @Test func everyEndToEndTestThatPostsKeysToTheProcessIsTagged() throws {
        for file in SourceScan.testFiles(under: "AwaazE2ETests") {
            for test in Self.untagged(in: try SourceScan.testText(of: file)) {
                Issue.record(
                    "\(file): \(test) posts keys with keysToProcess but lacks .tags(.keysToProcess), so a dropped key fails it instead of skipping (ADR 0013 D158). A test that posts keys through a helper of its own is out of this scan's reach."
                )
            }
        }
    }
}
