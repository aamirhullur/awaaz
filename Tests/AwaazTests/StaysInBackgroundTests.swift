import Foundation
import Testing

// ADR 0013 D35
@Suite nonisolated struct StaysInBackgroundTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "Awaaz/App/Presence.swift": (
            1,
            "applyPolicy only takes the Dock icon, with no activation, as an E2E run does too (ADR 0013 D22)"
        ),
        "Awaaz/MenuBar/AwaazStatusItem.swift": (
            2, "the meeting panel and its mark tag are non-activating panels, which take no focus"
        ),
        "Awaaz/Take/FocusReturn.swift": (
            1,
            "bringToFront calls the activate closure it is handed; returnFocus, which hands it over, checks the flag"
        ),
        "Awaaz/Take/CarryOutline.swift": (
            1, "the carry outline is a non-activating panel, which takes no focus"
        ),
        "Awaaz/Preview/PreviewPanel.swift": (
            1, "the pill is a non-activating panel, which takes no focus"
        ),
    ]

    static var frontCall: Regex<AnyRegexOutput> {
        try! Regex(
            #"\.activate\s*\(|(^|[^\w])activate\s*\(\s*\)|makeKeyAndOrderFront\s*\(|orderFrontRegardless\s*\(|setActivationPolicy\s*\(\s*\.regular\s*\)"#
        )
    }
    static var check: Regex<AnyRegexOutput> { SourceScan.regex(#"\bstaysInBackground\b"#) }

    static func unchecked(in text: String) -> Int {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        let bodies = code.matches(
            of: SourceScan.regex(#"\b(func\s+\w+|init[?!]?)\s*(<[^>{]*>)?\([^{]*\{"#)
        ).map {
            let open = code.utf8.distance(from: code.startIndex, to: $0.range.upperBound) - 1
            return open...IdleFreeTests.closing(bytes, from: open)
        }
        return SourceScan.offsets(of: frontCall, in: code).filter { offset in
            !bodies.contains {
                $0.contains(offset)
                    && String(decoding: bytes[$0], as: UTF8.self).contains(check)
            }
        }.count
    }

    @Test func aCallThatTakesTheFocusOutsideACheckedFunctionIsFound() {
        let code = """
            func open() {
                guard !E2EMode.staysInBackground else { return }
                NSApplication.shared.activate()
                window.makeKeyAndOrderFront(nil)
            }
            func show() {
                NSApplication.shared.activate()
                panel.orderFrontRegardless()
                app.activate(from: .current)
                NSApplication.shared.setActivationPolicy(.regular)
                NSApplication.shared.setActivationPolicy(.accessory)
                // window.makeKeyAndOrderFront(nil)
            }
            func returnFocus() async -> Bool {
                guard !E2EMode.staysInBackground else { return false }
                await activations.bringToFront(activate: { app.activate(from: .current) })
            }
            """
        #expect(Self.unchecked(in: code) == 4)
    }

    @Test func everyCallThatTakesTheFocusChecksTheE2EFlagOrIsReviewed() throws {
        var found: [String: Int] = [:]
        for file in SourceScan.files() where file.hasPrefix("Awaaz/") {
            let count = Self.unchecked(in: try SourceScan.text(of: file))
            if count > 0 { found[file] = count }
        }
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) has \(count) calls that activate the app, raise a window or take the Dock icon outside a function that checks E2EMode.staysInBackground; an E2E run must never take the focus (ADR 0013 D35), so check the flag there or review it in StaysInBackgroundTests"
            )
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record(
                "\(file) no longer takes the focus unchecked; remove it from StaysInBackgroundTests"
            )
        }
    }
}
