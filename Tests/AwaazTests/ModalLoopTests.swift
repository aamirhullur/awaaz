import AppKit
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0012 D69
@MainActor
@Suite struct ModalLoopTests {
    @MainActor final class Seen {
        var answered = false
        var runs = 0
    }

    static let childKey = "AWAAZ_MODAL_LOOP_CHILD"

    // ADR 0012 D70
    static var nestedLoop: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"popUp\(|popUpMenu\(|performClick|\.accessibilityPerformPress\(|runModal|popUpContextMenu|NSPrintOperation|RunLoop\b[\w.]*\s*\.\s*run\(|CFRunLoopRun"#
        )
    }

    static let reviewed: [String: (count: Int, why: String)] = [
        "Awaaz/Reliability/ModalLoop.swift": (
            3, "the one place a menu, an open panel or a click starts its loop"
        ),
        "AwaazHotkey/HotkeyMonitor.swift": (1, "the hotkey tap runs its own thread's run loop"),
        "AwaazInsert/FieldWatcher.swift": (1, "the field watcher runs its own thread's run loop"),
        "AwaazE2ETests/Harness/Presence.swift": (
            1, "the presence listener runs its own thread's run loop"
        ),
        "AwaazTests/ModalLoopTests.swift": (
            15,
            "the scan's own patterns and samples, and the loops each check runs in a child process of its own"
        ),
    ]

    static func loops(in text: String) -> Int {
        CommentLexer.uncommented(text, language: "swift").matches(of: nestedLoop).count
    }

    @Test func aWrappedOrIndirectLoopIsFound() {
        let code = """
            menu.popUp(
                positioning: nil, at: point, in: view)
            statusItem.popUpMenu(menu)
            button.perform(Selector(("performClick:")))
            button.accessibilityPerformPress()
            NSPrintOperation(view: view).run()
            RunLoop.current
                .run(mode: .default, before: .distantFuture)
            CFRunLoopRunInMode(.defaultMode, 1, false)
            // menu.popUp(positioning: nil, at: point, in: view)
            override func accessibilityPerformPress() -> Bool { true }
            level = .popUpMenu
            """
        #expect(Self.loops(in: code) == 7)
    }

    @Test func everyNestedLoopIsReviewed() throws {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            found[file] = Self.loops(in: try SourceScan.text(of: file))
        }
        for file in SourceScan.testFiles() where !file.hasPrefix("AwaazUITests/") {
            found[file] = Self.loops(in: try SourceScan.testText(of: file))
        }
        for (file, count) in found where count > 0 && Self.reviewed[file]?.count != count {
            Issue.record(
                "\(file) runs \(count) menu, modal or run loops; start a menu or modal through ModalLoop, and spin a run loop only on a thread of its own or in a child process (ADR 0012 D70)"
            )
        }
        for file in Self.reviewed.keys where (found[file] ?? 0) == 0 {
            Issue.record("\(file) no longer runs a loop; remove it from ModalLoopTests.reviewed")
        }
    }

    @Test func theUITestsSpinOneTestAtATimeAndStartNoModalLoop() throws {
        let harness = try SourceScan.testText(of: "AwaazUITests/OffscreenUI.swift")
        #expect(harness.contains(#"@Suite("Offscreen UI", .serialized)"#))
        for file in SourceScan.testFiles(under: "AwaazUITests") {
            let text = try SourceScan.testText(of: file)
            #expect(!text.contains("ModalLoop"), "\(file) starts a ModalLoop beside render waits")
            #expect(
                file == "AwaazUITests/OffscreenUI.swift" || !text.contains("\n@Suite"),
                "\(file) has a suite outside the serialized Offscreen UI suite")
        }
    }

    // ADR 0012 D71
    @Test func aSecondRequestWhileOneIsQueuedOrOpenIsDropped() async {
        let seen = Seen()
        ModalLoop.run {
            seen.runs += 1
            ModalLoop.run { seen.runs += 1 }
        }
        ModalLoop.run { seen.runs += 1 }
        #expect(await eventually { seen.runs >= 1 })
        await Task.yield()
        ModalLoop.run { seen.runs += 10 }
        #expect(await eventually { seen.runs == 11 })
    }

    static func inChild(_ check: String) throws {
        guard ProcessInfo.processInfo.environment[childKey] == nil else { return }
        let child = try TestingHelper.run(
            filter: "runsTheCheckAsked", adding: [childKey: check])
        #expect(child.succeeded, "\(check): \(child.report)")
    }

    @Test func aLoopInsideAMainActorJobHoldsTheMainQueue() throws { try Self.inChild("inside") }

    @Test func aLoopStartedThroughModalLoopLetsTheMainQueueAnswer() throws {
        try Self.inChild("through")
    }

    @Test func aClickStartedThroughModalLoopLetsTheMainQueueAnswer() throws {
        try Self.inChild("click")
    }

    @Test func aSpinInAMainActorJobRunsAQueuedLoopInsideThatJob() throws {
        try Self.inChild("hijacked")
    }

    static func spin(until done: () -> Bool, giveUp seconds: TimeInterval) {
        let giveUp = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < giveUp {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
    }

    static func probe(_ seen: Seen) {
        DispatchQueue.main.async { seen.answered = true }
        spin(until: { seen.answered }, giveUp: 2)
        seen.runs += 1
    }

    @Test func runsTheCheckAsked() async throws {
        guard let check = ProcessInfo.processInfo.environment[Self.childKey] else { return }
        let seen = Seen()
        switch check {
        case "inside":
            Task { @MainActor in Self.probe(seen) }
            try #require(await eventually { seen.runs == 1 })
            #expect(!seen.answered)
        case "through":
            Task { @MainActor in ModalLoop.run { Self.probe(seen) } }
            try #require(await eventually { seen.runs == 1 })
            #expect(seen.answered)
        case "click":
            Task { @MainActor in
                ModalLoop.click(pressing: { _ in Self.probe(seen) }) {
                    NSButton()
                } then: {
                }
            }
            try #require(await eventually { seen.runs == 1 })
            #expect(seen.answered)
        case "hijacked":
            Task { @MainActor in
                ModalLoop.run { Self.probe(seen) }
                Self.spin(until: { seen.runs == 1 }, giveUp: 3)
            }
            try #require(await eventually { seen.runs == 1 })
            #expect(!seen.answered)
        default:
            Issue.record("no check named \(check)")
        }
    }
}
