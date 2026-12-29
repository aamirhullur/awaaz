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

    nonisolated static let reviewed: [String: (count: Int, why: String)] = [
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
        "AwaazTests/ModalLoopTests.swift": (
            1, "the loops each check runs in a child process of its own"
        ),
    ]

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

// ADR 0013 D421
@Suite(.scan) nonisolated struct ModalLoopScanTests {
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
}
