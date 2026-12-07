import Foundation
import Testing

// ADR 0005 D213
@Suite nonisolated struct AXTimeoutTests {
    static var creation: Regex<AnyRegexOutput> {
        SourceScan.regex(#"AXUIElementCreate(Application|SystemWide)\s*\("#)
    }

    static func untimed(in text: String) -> [String] {
        let lines = SourceScan.code(text).components(separatedBy: "\n")
        var found: [String] = []
        for (index, line) in lines.enumerated() where line.contains(creation) {
            guard
                let name = line.firstMatch(
                    of: SourceScan.regex(
                        #"\b(?:let|var)\s+(\w+)\s*(?::[^=]+)?=\s*AXUIElementCreate"#))?.output[1]
                    .substring
            else {
                found.append(line.trimmingCharacters(in: .whitespaces))
                continue
            }
            let use = SourceScan.regex(#"\b\#(name)\b"#)
            let first = lines[(index + 1)...].first { $0.contains(use) } ?? ""
            if !first.contains(
                SourceScan.regex(#"AXUIElementSetMessagingTimeout\s*\(\s*\#(name)\b"#))
            {
                found.append(line.trimmingCharacters(in: .whitespaces))
            }
        }
        return found
    }

    @Test func anElementQueriedBeforeItsTimeoutIsFound() {
        let code = """
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            let system = AXUIElementCreateSystemWide()
            AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
            read(AXUIElementCreateApplication(pid))
            let other = AXUIElementCreateApplication(pid)
            // AXUIElementSetMessagingTimeout(other, 0.2)
            AXUIElementCopyAttributeValue(other, kAXWindowsAttribute as CFString, &value)
            """
        #expect(Self.untimed(in: code).count == 3)
    }

    @Test func everyAccessibilityElementGetsItsTimeoutBeforeItsFirstQuery() throws {
        for file in SourceScan.files()
        where file.hasPrefix("AwaazInsert/") || file.hasPrefix("AwaazContext/") {
            for line in Self.untimed(in: try SourceScan.text(of: file)) {
                Issue.record(
                    "\(file): \(line) is queried without AXUIElementSetMessagingTimeout first, so a stalled app can hold the take for the system's 6 s default (ADR 0005 D213)"
                )
            }
        }
    }
}
