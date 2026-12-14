import Foundation
import Testing

// ADR 0005 D213
@Suite(.scan) nonisolated struct AXTimeoutTests {
    static let bound = 0.5

    static var creation: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\bAXUIElementCreate(Application|SystemWide)\s*\("#)
    }
    static var timeout: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\bAXUIElementSetMessagingTimeout\s*\(\s*(\w+)\s*,\s*([^)]*?)\s*\)"#)
    }

    static func short(_ value: Substring) -> Bool {
        if value.wholeMatch(
            of: SourceScan.regex(#"((\w+)\s*\.\s*)?(messagingTimeout|walkTimeout)"#))
            != nil
        {
            return true
        }
        return Double(value).map { $0 > 0 && $0 <= bound } ?? false
    }

    static func bounds(in text: String) -> [String] {
        SourceScan.statements(of: text).filter { statement in
            statement.code.contains(
                SourceScan.regex(#"\b(messagingTimeout|walkTimeout)\s*(:[^=]*)?=\s*"#))
                && !(statement.code.firstMatch(of: SourceScan.regex(#"=\s*([0-9.]+)\s*$"#))
                    .flatMap { Double($0.output[1].substring ?? "") }.map { $0 > 0 && $0 <= bound }
                    ?? false)
        }.map(\.code)
    }

    static func untimed(in text: String) -> [String] {
        let statements = SourceScan.statements(of: text)
        let code = SourceScan.code(text)
        var found: [String] = []
        for (index, statement) in statements.enumerated() {
            for call in statement.code.matches(of: timeout) {
                if !short(call.output[2].substring ?? "") { found.append(statement.code) }
            }
            guard statement.code.contains(creation) else { continue }
            guard
                let name = statement.code.firstMatch(
                    of: SourceScan.regex(
                        #"^(?:let|var)\s+(\w+)\s*(?::[^=]+)?=\s*AXUIElementCreate\w*\s*\([^()]*\)$"#
                    )
                )?.output[1].substring
            else {
                found.append(statement.code)
                continue
            }
            let use = SourceScan.regex(#"\b\#(name)\b"#)
            let scope = SourceScan.openBraces(at: statement.offset, in: code)
            guard let first = statements[(index + 1)...].first(where: { $0.code.contains(use) }),
                let call = first.code.wholeMatch(of: timeout),
                call.output[1].substring == name,
                SourceScan.openBraces(at: first.offset, in: code) == scope
            else {
                found.append(statement.code)
                continue
            }
        }
        return found
    }

    @Test func anElementQueriedBeforeItsTimeoutOrGivenALongOrConditionalOneIsFound() {
        let code = """
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            let system = AXUIElementCreateSystemWide()
            AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
            read(AXUIElementCreateApplication(pid))
            let other = AXUIElementCreateApplication(pid)
            // AXUIElementSetMessagingTimeout(other, 0.2)
            AXUIElementCopyAttributeValue(other, kAXWindowsAttribute as CFString, &value)
            let slow = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(slow, 60)
            let maybe = AXUIElementCreateApplication(pid)
            if careful { AXUIElementSetMessagingTimeout(maybe, 0.2) }
            let split = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(
                split, AccessibilityFocusReader.messagingTimeout)
            """
        #expect(
            Self.untimed(in: code) == [
                "let system = AXUIElementCreateSystemWide()",
                "read(AXUIElementCreateApplication(pid))",
                "let other = AXUIElementCreateApplication(pid)",
                "AXUIElementSetMessagingTimeout(slow, 60)",
                "let maybe = AXUIElementCreateApplication(pid)",
            ])
    }

    @Test func aLongBoundIsFound() {
        #expect(Self.bounds(in: "static let messagingTimeout: Float = 6").count == 1)
        #expect(Self.bounds(in: "static let walkTimeout: Float = 0.05").isEmpty)
    }

    @Test func everyAccessibilityElementGetsAShortTimeoutBeforeItsFirstQuery() throws {
        var read = 0
        for file in SourceScan.files()
        where file.hasPrefix("AwaazInsert/") || file.hasPrefix("AwaazContext/")
            || file.hasPrefix("AwaazCore/")
        {
            let text = try SourceScan.text(of: file)
            read += text.matches(of: Self.creation).count
            for statement in Self.untimed(in: text) + Self.bounds(in: text) {
                Issue.record(
                    "\(file): \(statement) leaves an Accessibility element without a timeout of 0.5 s or less, set unconditionally before its first query, so a stalled app can hold the take for the system's 6 s default (ADR 0005 D213)"
                )
            }
        }
        #expect(read > 0, "no Accessibility element was found; this check reads nothing")
    }
}
