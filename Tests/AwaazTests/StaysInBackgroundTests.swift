import Foundation
import Testing

// ADR 0013 D35
@Suite(.scan) nonisolated struct StaysInBackgroundTests {
    static let reviewed: [String: SourceScan.Review] = [
        "Awaaz/E2E/BenchControl.swift": .init(
            ["NSApplication.shared.activate()", "main?.makeKeyAndOrderFront(nil)"],
            "bench branch only: a window in front is measured on a runner nobody uses"
        ),
        "Awaaz/App/Presence.swift": .init(
            [
                "application.setActivationPolicy(.regular)",
                "NSApplication.shared.setActivationPolicy(.regular)",
            ],
            "applyPolicy only takes the Dock icon, with no activation, and only in an app that applies its policy, which an E2E run's does not; activateAsRegular takes it without activation when the flag is set (ADR 0013 D22)"
        ),
        "Awaaz/MenuBar/AwaazStatusItem.swift": .init(
            ["window.makeKeyAndOrderFront(nil)", "window.orderFrontRegardless()"],
            "the meeting panel takes the keys without activating the app, and its mark tag never takes them; an E2E test that opens the panel waits for it to close before it ends (ADR 0013 D415)"
        ),
        "Awaaz/Take/FocusReturn.swift": .init(
            ["guard activate() else { return false }"],
            "bringToFront calls the activate closure it is handed; returnFocus, which hands it over, checks the flag"
        ),
        "Awaaz/MenuBar/DropCard.swift": .init(
            ["orderFrontRegardless()"],
            "the saved card hangs the meeting panel, a non-activating panel, which takes no focus"
        ),
        "Awaaz/Take/CarryOutline.swift": .init(
            ["panel.orderFrontRegardless()"],
            "the carry outline is a non-activating panel, which takes no focus"
        ),
        "Awaaz/Preview/PreviewPanel.swift": .init(
            ["orderFrontRegardless()"], "the pill is a non-activating panel, which takes no focus"
        ),
    ]

    static var frontCall: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\.\s*activate\s*\(|\#(SourceScan.name("activate"))\s*\(\s*\)|\bmakeKeyAndOrderFront\s*\(|\borderFrontRegardless\s*\(|\bsetActivationPolicy\s*\(\s*\.regular\s*\)"#
        )
    }
    static let flag = #"(E2EMode\s*\.\s*)?staysInBackground\b"#
    static var negatedIf: Regex<AnyRegexOutput> {
        SourceScan.regex(#"^\s*(else\s+)?if\b[^{]*!\s*\#(flag)"#)
    }
    static var guardStatement: Regex<AnyRegexOutput> {
        SourceScan.regex(#"^guard\b.*!\s*\#(flag).*\belse\s*\{"#)
    }
    static var earlyReturn: Regex<AnyRegexOutput> {
        SourceScan.regex(#"^if\s+\#(flag)\s*\{"#)
    }

    static func unchecked(in text: String) -> [String] {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        let statements = SourceScan.statements(of: text)
        let exits: [(scopes: [Int], end: Int)] = statements.compactMap { statement in
            let isGuard = statement.code.contains(guardStatement)
            guard isGuard || statement.code.contains(earlyReturn) else { return nil }
            guard let open = bytes[statement.offset...].firstIndex(of: UInt8(ascii: "{")) else {
                return nil
            }
            let end = IdleFreeTests.closing(bytes, from: open)
            let block = String(decoding: bytes[open...end], as: UTF8.self)
            guard isGuard || block.contains(SourceScan.regex(#"\breturn\b"#)) else { return nil }
            return (SourceScan.openBraces(at: statement.offset, in: code), end)
        }
        return statements.filter { statement in
            guard statement.code.contains(frontCall) else { return false }
            let scopes = SourceScan.openBraces(at: statement.offset, in: code)
            let headers = SourceScan.headers(around: statement.offset, in: code)
            if headers.contains(where: { header in
                (header.split(separator: "\n").last ?? "").contains(negatedIf)
            }) {
                return false
            }
            return !exits.contains { exit in
                exit.end < statement.offset && exit.scopes.count <= scopes.count
                    && Array(scopes.prefix(exit.scopes.count)) == exit.scopes
            }
        }.map(\.code)
    }

    @Test func aCallThatTakesTheFocusWithNoCheckBeforeItIsFound() {
        let code = """
            func open() {
                guard !E2EMode.staysInBackground else { return }
                NSApplication.shared.activate()
                window.makeKeyAndOrderFront(nil)
            }
            func before() {
                NSApplication.shared.activate()
                guard !E2EMode.staysInBackground else { return }
            }
            func branch() {
                if !E2EMode.staysInBackground {
                    panel.orderFrontRegardless()
                }
                if E2EMode.staysInBackground {
                    NSApplication.shared.setActivationPolicy(
                        .regular)
                    return
                }
                app.activate(from: .current)
            }
            func show() {
                Darwin.activate()
                NSApplication.shared.setActivationPolicy(.accessory)
                // window.makeKeyAndOrderFront(nil)
            }
            func other() {
                if E2EMode.staysInBackground { log() }
                window.makeKeyAndOrderFront(nil)
            }
            """
        #expect(
            Self.unchecked(in: code) == [
                "NSApplication.shared.activate()",
                "NSApplication.shared.setActivationPolicy(.regular)",
                "Darwin.activate()",
                "window.makeKeyAndOrderFront(nil)",
            ])
    }

    static func found() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() where file.hasPrefix("Awaaz/") {
            let calls = Self.unchecked(in: try SourceScan.text(of: file))
            if !calls.isEmpty { found[file] = calls }
        }
        return found
    }

    @Test func everyCallThatTakesTheFocusChecksTheE2EFlagOrIsReviewed() throws {
        for difference in SourceScan.differences(
            try Self.found(), Self.reviewed,
            rule:
                "it activates the app, raises a window or takes the Dock icon with no check of E2EMode.staysInBackground before it, and an E2E run must never take the focus (ADR 0013 D35; a call reached through a helper or a closure handed in is out of this scan's reach)",
            list: "StaysInBackgroundTests")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }
}
