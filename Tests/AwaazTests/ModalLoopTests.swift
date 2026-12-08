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
        var answeredInLoop = false
        var runs = 0
        var innerRan = false
        var innerRanWhileOpen = false
    }

    nonisolated static let childKey = "AWAAZ_MODAL_LOOP_CHILD"

    // ADR 0012 D70
    static var nestedLoop: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"popUp\(|popUpMenu\(|performClick|\.accessibilityPerformPress\(|runModal|popUpContextMenu|NSPrintOperation|RunLoop\b[\w.]*\s*\.\s*run\(|\.\s*run\(\s*(?:mode|until):|CFRunLoopRun|waitUntilExit|nextEvent\(matching:|trackEvents\(matching:|acceptInput\(forMode:"#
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
        "Awaaz/Reliability/HangWatchdog.swift": (
            2, "the watchdog's own thread waits for its sample and footprint tools"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            1, "the relaunch helper's own process, with no main actor work to hold"
        ),
        "AwaazAudioTests/CallTapTests.swift": (
            1, "a test process that does not link the app, so no ModalLoop block can be waiting"
        ),
        "AwaazRemoteTests/AccessKindsTests.swift": (
            2, "a test process that does not link the app, so no ModalLoop block can be waiting"
        ),
        "AwaazE2ETests/VisualTests.swift": (
            1,
            "the E2E process drives the app from outside, one test at a time, and starts no ModalLoop"
        ),
        "AwaazE2ETests/LeaksTests.swift": (
            1,
            "the E2E process drives the app from outside, one test at a time, and starts no ModalLoop"
        ),
        "AwaazTests/BlockingCallsTests.swift": (1, "the blocking-call scan's own pattern"),
        "AwaazTests/ModalLoopTests.swift": (
            19,
            "the scan's own patterns and samples, and the loops each check runs in a child process of its own"
        ),
    ]

    static func loops(in text: String) -> Int {
        text.matches(of: nestedLoop).count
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
            process.waitUntilExit()
            let event = NSApp.nextEvent(matching: .any, until: .distantFuture, inMode: .default, dequeue: true)
            window.trackEvents(matching: .leftMouseUp, timeout: 1, mode: .eventTracking) { _, _ in }
            RunLoop.main.acceptInput(forMode: .default, before: .distantFuture)
            let loop = RunLoop.current
            loop.run(until: .distantFuture)
            try child.run()
            override func accessibilityPerformPress() -> Bool { true }
            level = .popUpMenu
            """
        #expect(Self.loops(in: code) == 12)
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
    @Test func aSecondRequestWhileOneIsQueuedIsDropped() async {
        let seen = Seen()
        ModalLoop.run {
            seen.runs += 1
            ModalLoop.run { seen.runs += 1 }
        }
        ModalLoop.run { seen.runs += 100 }
        #expect(await eventually { seen.runs >= 2 })
        await Task.yield()
        ModalLoop.run { seen.runs += 10 }
        #expect(await eventually { seen.runs == 12 })
    }

    nonisolated static let marker = "modal loop check done: "

    // ADR 0012 D70
    nonisolated static func inChild(_ check: String) async throws {
        guard ProcessInfo.processInfo.environment[childKey] == nil else { return }
        let child = try await TestingHelper.run(
            filter: "runsTheCheckAsked", adding: [childKey: check])
        #expect(child.succeeded, "\(check): \(child.report)")
        #expect(child.errors.contains(marker + check), "\(check) never finished: \(child.report)")
    }

    @Test func aLoopInsideAMainActorJobHoldsTheMainQueue() async throws {
        try await Self.inChild("inside")
    }

    @Test func aLoopStartedThroughModalLoopLetsTheMainQueueAnswer() async throws {
        try await Self.inChild("through")
    }

    @Test func aClickStartedThroughModalLoopLetsTheMainQueueAnswer() async throws {
        try await Self.inChild("click")
    }

    @Test func aSpinInAMainActorJobRunsAQueuedLoopInsideThatJob() async throws {
        try await Self.inChild("hijacked")
    }

    // ADR 0012 D71
    @Test func aRequestFromInsideAnOpenLoopRunsWhileItIsOpen() async throws {
        try await Self.inChild("nested")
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
        seen.answeredInLoop = seen.answered
        seen.runs += 1
    }

    @Test func runsTheCheckAsked() async throws {
        guard let check = ProcessInfo.processInfo.environment[Self.childKey] else { return }
        let seen = Seen()
        switch check {
        case "inside":
            Task { @MainActor in Self.probe(seen) }
            try #require(await eventually { seen.runs == 1 })
            #expect(!seen.answeredInLoop)
        case "through":
            Task { @MainActor in ModalLoop.run { Self.probe(seen) } }
            try #require(await eventually { seen.runs == 1 })
            #expect(seen.answeredInLoop)
        case "click":
            Task { @MainActor in
                ModalLoop.click(pressing: { _ in Self.probe(seen) }) {
                    NSButton()
                } then: {
                }
            }
            try #require(await eventually { seen.runs == 1 })
            #expect(seen.answeredInLoop)
        case "hijacked":
            Task { @MainActor in
                ModalLoop.run { Self.probe(seen) }
                Self.spin(until: { seen.runs == 1 }, giveUp: 3)
            }
            try #require(await eventually { seen.runs == 1 })
            #expect(!seen.answeredInLoop)
        case "nested":
            Task { @MainActor in
                ModalLoop.run {
                    ModalLoop.run { seen.innerRan = true }
                    Self.spin(until: { seen.innerRan }, giveUp: 2)
                    seen.innerRanWhileOpen = seen.innerRan
                    seen.runs += 1
                }
            }
            try #require(await eventually { seen.runs == 1 })
            #expect(seen.innerRanWhileOpen, "a menu item's action asked for a chooser")
        default:
            Issue.record("no check named \(check)")
        }
        FileHandle.standardError.write(Data((Self.marker + check + "\n").utf8))
    }
}
