import Foundation
import Testing

// ADR 0005 D255
@Suite nonisolated struct AccessibilityStartTests {
    static let owner = "AwaazCore/AccessibilityStart.swift"

    static var creation: Regex<AnyRegexOutput> {
        SourceScan.regex(
            SourceScan.name("AXUIElementCreateApplication|AXUIElementCreateSystemWide") + #"\s*\("#)
    }

    static func creations(in text: String) -> Int {
        SourceScan.code(text).matches(of: creation).count
    }

    @Test(arguments: [
        "let app = AXUIElementCreateApplication(pid)",
        "let system = AXUIElementCreateSystemWide()",
        "read(AXUIElementCreateApplication (pid))",
        "let app = ApplicationServices.AXUIElementCreateApplication(pid)",
    ])
    func anElementMadeByHandIsFound(code: String) {
        #expect(Self.creations(in: code) == 1, "missed: \(code)")
    }

    @Test(arguments: [
        "guard let app = AccessibilityStart.app(pid) else { return nil }",
        "// let system = AXUIElementCreateSystemWide()",
        #"let text = "AXUIElementCreateApplication(pid)""#,
        "let made = MyAXUIElementCreateApplication(pid)",
    ])
    func anElementFromTheOwnerIsNotFound(code: String) {
        #expect(Self.creations(in: code) == 0, "counted: \(code)")
    }

    @Test(.scan) func onlyAccessibilityStartMakesAnElementToAsk() throws {
        var owned = 0
        for file in SourceScan.files() {
            let found = Self.creations(in: try SourceScan.text(of: file))
            if file == Self.owner {
                owned = found
            } else if found > 0 {
                Issue.record(
                    "\(file) makes \(found) Accessibility elements by hand; start each request from AccessibilityStart, the one place that asks the system-wide element only on the main thread and never makes Awaaz's own app element off it: the system answers a request to Awaaz in this process, on the calling thread, where its main actor code traps (ADR 0005 D255)"
                )
            }
        }
        #expect(owned > 0, "\(Self.owner) makes no Accessibility element; this check reads nothing")
    }
}
