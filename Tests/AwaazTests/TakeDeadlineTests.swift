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
    }

    func withRig(
        recognizer: FakeRecognizer,
        capture: FakeCapture = FakeCapture(),
        liveBudgets: (quiet: Duration, words: Duration, limit: Duration) = (
            TakeCoordinator.quietLiveBudget, TakeCoordinator.liveBudget, TakeCoordinator.liveLimit
        ),
        releaseDeadline: Duration = TakeCoordinator.stuckAfter,
        routed: Bool = false,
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
            parts.otherAudio = FakeOtherAudio(audible: false)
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
                    clock: clock))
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

    // ADR 0001 D64
    @Test func aPressRightAfterAQuietTapRecordsBehindTheRouter() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishHangs: true, slowFinishes: 1)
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
