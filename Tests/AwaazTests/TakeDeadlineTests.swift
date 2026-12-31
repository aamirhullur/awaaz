import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0001 D62
@Suite struct TakeDeadlineTests {
    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let recognizer: FakeRecognizer
        let store: TakeStore
        let clock: TestClock
        let pastes: PasteLog
    }

    enum Step: CaseIterable {
        case finalizing, shaping, inserting, storing
    }

    func withRig(
        recognizer: FakeRecognizer,
        capture: FakeCapture = FakeCapture(),
        liveBudgets: (quiet: Duration, words: Duration, limit: Duration) = (
            TakeCoordinator.quietLiveBudget, TakeCoordinator.liveBudget, TakeCoordinator.liveLimit
        ),
        releaseDeadline: Duration = TakeCoordinator.stuckAfter,
        routed: Bool = false,
        prepare: (inout TakeCoordinator.Parts) -> Void = { _ in },
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-deadline-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let pastes = PasteLog()
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            // ADR 0013 D233
            parts.otherAudio = FakeOtherAudio(playing: nil)
            parts.capture = capture
            // ADR 0013 D238
            parts.recognizer =
                routed ? RoutedRecognizer(apple: recognizer, unified: nil) : recognizer
            parts.focus = FakeFocus()
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            parts.liveBudgets = liveBudgets
            parts.releaseDeadline = releaseDeadline
            let clock = TestClock()
            parts.clock = clock
            prepare(&parts)
            let preview = PreviewModel(clock: clock)
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(),
                vocabulary: VocabularyModel(),
                settings: Settings(
                    locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            defer {
                recognizer.endSlowFinishes()
                clock.stop()
            }
            try await body(
                Rig(
                    coordinator: coordinator, preview: preview, recognizer: recognizer,
                    store: store,
                    clock: clock, pastes: pastes))
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    private func speak(_ rig: Rig) async throws {
        let fed = rig.recognizer.fed
        let stored = try rig.store.takes(limit: 100).count
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        #expect(await eventually { (try? rig.store.takes(limit: 100).count) == stored + 1 })
    }

    @Test func aTakePressedWhileTheModelsLoadIsRefusedAndTheNextOneRecords() async throws {
        try await withRig(recognizer: FakeRecognizer(takes: ["hello"], refusals: 1)) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(
                await eventually {
                    rig.preview.phase
                        == .error("Preparing the English model. Try again in a moment.")
                })
            #expect(rig.coordinator.activity == .error(TakeFailure.enginePreparing.description))
            rig.coordinator.hotkeyEvent(.up)
            try await speak(rig)
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    @Test func aVoicedTakeWhoseFinishNeverComesFailsAtTheLiveLimit() async throws {
        let recognizer = FakeRecognizer(takes: ["", "hello"], finishHangs: true)
        try await withRig(recognizer: recognizer) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            let released = rig.clock.now
            rig.coordinator.hotkeyEvent(.up)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                    rig.preview.phase == .error("Recognition failed. Try again.")
                })
            #expect(released.duration(to: rig.clock.now) >= TakeCoordinator.liveLimit)
            let stored = try rig.store.takes(limit: 100)
            #expect(stored.isEmpty)
        }
    }

    @Test func aTakeStillRunningAtTheDeadlineIsDroppedAndTheNextOneRecords() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishHangs: true, slowFinishes: 1)
        try await withRig(
            recognizer: recognizer,
            liveBudgets: (quiet: .seconds(60), words: .seconds(60), limit: .seconds(60))
        ) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            let released = rig.clock.now
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await rig.clock.run(budget: TakeCoordinator.stuckAfter + .seconds(1)) {
                    rig.preview.phase == .error("The take did not finish. Try again.")
                }
            )
            #expect(released.duration(to: rig.clock.now) >= TakeCoordinator.stuckAfter)
            #expect(rig.coordinator.activity == .error(TakeFailure.stuck.description))
            try await speak(rig)
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
        }
    }

    private func withTake(
        heldAt step: Step, _ body: (Rig, _ release: () -> Void) async throws -> Void
    ) async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello"], finishHangs: step == .finalizing, slowFinishes: 1)
        let focus = FakeFocus()
        let accessibility = FakeAccessibility()
        let saves = LandingTakeTests.HeldSaves()
        switch step {
        case .finalizing: break
        case .shaping: accessibility.gate.close()
        case .inserting: focus.gate.close()
        case .storing: saves.holdNext(.beforeSaving)
        }
        let release = {
            accessibility.gate.release()
            focus.gate.release()
            saves.release()
        }
        defer { release() }
        try await withRig(
            recognizer: recognizer,
            liveBudgets: (quiet: .seconds(60), words: .seconds(60), limit: .seconds(60)),
            prepare: { parts in
                parts.focus = focus
                parts.accessibility = accessibility
                parts.frontApp = { LandingTakeTests.app }
                parts.save = { try await saves.save($0, audio: $1, to: $2) }
            }
        ) { rig in
            // ADR 0013 D445
            defer { release() }
            rig.coordinator.hotkeyEvent(.down)
            try #require(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            try #require(
                await eventually {
                    switch step {
                    case .finalizing: rig.recognizer.finishesWaiting == 1
                    case .shaping:
                        accessibility.gate.isHolding && rig.coordinator.takePhases == ["shaping"]
                    case .inserting: focus.gate.isHolding
                    case .storing: saves.isHolding
                    }
                })
            #expect(rig.coordinator.takePhases == ["\(step)"])
            try await body(rig, release)
            let landed = step == .storing ? 2 : 1
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == landed })
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(rig.pastes.strokes == landed)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D57
    @Test(arguments: Step.allCases)
    func aTakeStuckAtAnyStepIsDroppedAndTheNextOneLands(step: Step) async throws {
        try await withTake(heldAt: step) { rig, release in
            try #require(
                await rig.clock.run(budget: TakeCoordinator.stuckAfter + .seconds(1)) {
                    rig.preview.phase == .error("The take did not finish. Try again.")
                })
            #expect(!rig.coordinator.hasTakeInFlight)
            #expect(rig.coordinator.activity == .error(TakeFailure.stuck.description))
            release()
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 20 })
            rig.coordinator.hotkeyEvent(.up)
        }
    }

    // ADR 0001 D24
    @Test(arguments: Step.allCases)
    func aLockReplacesItsTapTakeAtAnyStep(step: Step) async throws {
        try await withTake(heldAt: step) { rig, release in
            rig.coordinator.hotkeyEvent(.lock)
            #expect(rig.coordinator.takePhases == ["armed"])
            #expect(rig.preview.isLocked)
            release()
            #expect(await eventually { rig.recognizer.fed == 20 })
            rig.coordinator.hotkeyEvent(.up)
        }
    }

    // ADR 0001 D63
    @Test func aPressRightAfterAQuietTapWithASlowFinishRecords() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishHangs: true, slowFinishes: 1)
        try await withRig(recognizer: recognizer, capture: FakeCapture(amplitude: 0.001)) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.quietLiveBudget + .seconds(1)) {
                    !rig.coordinator.hasTakeInFlight
                })
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= 20 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 1 })
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D65
    @Test func aPressRightAfterAQuietTapWaitsForTheCancel() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(
            recognizer: recognizer, capture: FakeCapture(amplitude: 0.001), routed: true
        ) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.quietLiveBudget + .seconds(1)) {
                    !rig.coordinator.hasTakeInFlight
                })
            try #require(await eventually { rig.recognizer.cancelsWaiting == 1 })
            rig.coordinator.hotkeyEvent(.down)
            try #require(await eventually { rig.coordinator.hasTakeInFlight })
            rig.recognizer.endCancels()
            #expect(await eventually { rig.recognizer.fed >= 20 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 1 })
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }
}
