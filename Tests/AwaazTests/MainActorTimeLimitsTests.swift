import Foundation
import Testing

// ADR 0013 D354
@Suite(.scan) nonisolated struct MainActorTimeLimitsTests {
    static let mainActorTargets = ["AwaazTests", "AwaazUITests", "AwaazE2ETests"]

    static let reviewed: [String: SourceScan.Review] = [:]

    static var limit: Regex<AnyRegexOutput> { SourceScan.regex(#"\.\s*timeLimit\s*\("#) }

    static func mainActorLimits(in text: String) -> [String] {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        let stops: Set<UInt8> = [UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: ";")]
        return SourceScan.offsets(of: limit, in: code).compactMap { offset in
            var start = offset
            while start > 0, !stops.contains(bytes[start - 1]) { start -= 1 }
            let before = String(decoding: bytes[start..<offset], as: UTF8.self)
            var end = offset
            var depth = 0
            while end < bytes.count {
                let byte = bytes[end]
                if byte == UInt8(ascii: "(") || byte == UInt8(ascii: "[") { depth += 1 }
                if byte == UInt8(ascii: ")") || byte == UInt8(ascii: "]") {
                    depth = max(depth - 1, 0)
                }
                if depth == 0, stops.contains(byte) { break }
                end += 1
            }
            let declaration = SourceScan.tidy(
                own(before) + String(decoding: bytes[offset..<end], as: UTF8.self))
            let enclosing = SourceScan.headers(around: offset, in: code).map(own)
            return runsOnTheMainActor([declaration] + enclosing) ? declaration : nil
        }
    }

    static func own(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        var first = lines.lastIndex { !$0.isEmpty } ?? 0
        while first > 0, lines[first - 1].hasPrefix("@") { first -= 1 }
        return lines[first...].joined(separator: " ")
    }

    static func runsOnTheMainActor(_ declarations: [String]) -> Bool {
        for declaration in declarations {
            if declaration.contains(
                SourceScan.regex(#"\bnonisolated\b|@concurrent\b|\bactor\s+\w"#))
            {
                return false
            }
            if declaration.contains(SourceScan.regex(#"@MainActor\b"#)) { return true }
        }
        return true
    }

    // ADR 0013 D354
    static func found() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for target in Self.mainActorTargets {
            for file in SourceScan.testFiles(under: target) {
                let limits = Self.mainActorLimits(in: try SourceScan.testText(of: file))
                if !limits.isEmpty { found[file] = limits }
            }
        }
        return found
    }

    @Test func noMainActorTestCarriesATimeLimit() throws {
        for difference in SourceScan.differences(
            try Self.found(), Self.reviewed,
            rule:
                "drop the limit, which counts the test's wait for the main actor; a hang still fails at eventually's limit or verify.py's bundle limit (ADR 0013 D354)",
            list: "MainActorTimeLimitsTests.reviewed")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    @Test(arguments: [
        "@Suite(.timeLimit(.minutes(1))) struct CardTests {\n@Test func a() {}\n}",
        "@MainActor @Suite struct CardTests {\n@Test(.timeLimit(.minutes(3)))\nfunc a() async {}\n}",
        "struct CardTests {\n@Test(.timeLimit(.minutes(1)), arguments: [false, true])\nfunc a(on: Bool) throws {}\n}",
        "nonisolated struct CardTests {\n@MainActor @Test(.timeLimit(.minutes(1))) func a() {}\n}",
        "@Suite struct Outer {\n@Suite(.timeLimit(.minutes(1))) struct Inner {\n@Test func a() {}\n}\n}",
        "@MainActor struct CardTests {\nnonisolated static let said = 1\n@Test(.timeLimit(.minutes(1)))\nfunc a() {}\n}",
        "nonisolated let said = 1\n@MainActor struct CardTests {\n@Test(.timeLimit(.minutes(1))) func a() {}\n}",
    ])
    func aLimitOnAMainActorTestIsFound(code: String) {
        #expect(Self.mainActorLimits(in: code).count == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "@Suite nonisolated struct CardTests {\n@Test(.timeLimit(.minutes(1))) func a() {}\n}",
        "@MainActor struct CardTests {\n@Test(.timeLimit(.minutes(1))) nonisolated func a() {}\n}",
        "@Suite(.timeLimit(.minutes(10)))\nnonisolated struct SoakTests {\n@Test func a() {}\n}",
        "struct CardTests {\n@Test(.timeLimit(.minutes(1))) @concurrent func a() async {}\n}",
        "struct CardTests {\n// @Test(.timeLimit(.minutes(1)))\n@Test func a() {}\n}",
        "let fixture = \"@Test(.timeLimit(.minutes(1))) func a() {}\"",
    ])
    func aLimitOffTheMainActorACommentOrAStringIsNotFound(code: String) {
        #expect(Self.mainActorLimits(in: code).isEmpty, "counted: \(code)")
    }

    @Test func aLimitIsReportedAsItsDeclarationAlone() {
        let code =
            "@MainActor @Suite(.timeLimit(.minutes(1))) struct CardTests {\n@Test func a() {}\n}"
        #expect(
            Self.mainActorLimits(in: code) == [
                "@MainActor @Suite(.timeLimit(.minutes(1))) struct CardTests"
            ])
    }
}
