import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

/// A take never waits for the engine without end: one pressed while the models load is refused
/// and says so, one whose live finish never comes fails at the live limit, and one still running
/// long after its release is dropped by its own deadline. Each leaves the next press free.
@Suite struct TakeDeadlineTests {
    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let recognizer: FakeRecognizer
        let store: TakeStore
        /// The clock the take's deadlines sleep on, which only the test moves.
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
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let pastes = PasteLog()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        // Never the Mac's own audio: muting is on by default.
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.capture = capture
        // Behind the router the app uses, which has its own idea of the engine in use.
        parts.recognizer =
            routed ? RoutedRecognizer(apple: recognizer, unified: nil) : recognizer
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        parts.liveBudgets = liveBudgets
        parts.releaseDeadline = releaseDeadline
        let clock = TestClock()
        parts.clock = clock
        let preview = PreviewModel(clock: clock)
        let profiles = ProfilesModel()
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(profiles: profiles),
            vocabulary: VocabularyModel(), profiles: profiles,
            settings: Settings(
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
            parts: parts)
        coordinator.store = store
        defer {
            recognizer.endSlowFinishes()
            clock.stop()
        }
        try await body(
            Rig(
                coordinator: coordinator, preview: preview, recognizer: recognizer, store: store,
                clock: clock))
    }

    /// Holds the key until the recognizer heard the tone, lets go, and waits for the take to
    /// be stored.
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

    /// The live finish's wait reads the clock as it polls, so the clock moves in steps here,
    /// and the take fails once a whole live limit of it has passed, never before.
    @Test func aVoicedTakeWhoseFinishNeverComesFailsAtTheLiveLimit() async throws {
        let recognizer = FakeRecognizer(takes: ["", "hello"], finishDelay: .seconds(30))
        try await withRig(recognizer: recognizer) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            let released = rig.clock.now
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await rig.clock.run(
                    budget: TakeCoordinator.liveLimit + .seconds(1), stepping: .seconds(1)
                ) { rig.preview.phase == .error("Recognition failed. Try again.") })
            #expect(released.duration(to: rig.clock.now) >= TakeCoordinator.liveLimit)
            let stored = try rig.store.takes(limit: 100)
            #expect(stored.isEmpty)
        }
    }

    @Test func aTakeStillRunningAtTheDeadlineIsDroppedAndTheNextOneRecords() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishDelay: .seconds(30), slowFinishes: 1)
        // Live budgets past the release deadline, so the deadline is what ends the take.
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

    /// A quiet tap ends with nothing heard once its slow finish passes the quiet budget. The next
    /// press must neither start over that finish nor wait for it: the finish is abandoned.
    @Test func aPressRightAfterAQuietTapWithASlowFinishRecords() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishDelay: .seconds(30), slowFinishes: 1)
        try await withRig(recognizer: recognizer, capture: FakeCapture(amplitude: 0.001)) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await rig.clock.run(
                    budget: TakeCoordinator.quietLiveBudget + .seconds(1),
                    stepping: .milliseconds(100)
                ) { !rig.coordinator.hasTakeInFlight })
            rig.coordinator.hotkeyEvent(.down)
            // Room for the next take to reach the recognizer, if its turn was let go early.
            try await Task.sleep(for: .milliseconds(500))
            #expect(rig.recognizer.violations.isEmpty)
            // Well inside the stuck finish's 30 s, so a take waiting for that finish fails here.
            #expect(await eventually(timeout: .seconds(5)) { rig.recognizer.fed >= 20 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 1 })
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    /// The same through the router: the abandoned finish's engine must still hear the cancel.
    @Test func aPressRightAfterAQuietTapRecordsBehindTheRouter() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishDelay: .seconds(30), slowFinishes: 1)
        try await withRig(
            recognizer: recognizer, capture: FakeCapture(amplitude: 0.001), routed: true
        ) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await rig.clock.run(
                    budget: TakeCoordinator.quietLiveBudget + .seconds(1),
                    stepping: .milliseconds(100)
                ) { !rig.coordinator.hasTakeInFlight })
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually(timeout: .seconds(5)) { rig.recognizer.fed >= 20 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 1 })
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    /// The abandoned finish returns as soon as its cancel begins, while the engine still holds
    /// the session it is putting away. The next take waits for the cancel, not the finish: let
    /// through on the finish, its start met the open session and failed as Recognition failed.
    @Test func aPressRightAfterAQuietTapWaitsForTheCancel() async throws {
        let recognizer = FakeRecognizer(
            takes: ["", "hello"], finishDelay: .seconds(30), slowFinishes: 1,
            cancelDelay: .seconds(1))
        try await withRig(
            recognizer: recognizer, capture: FakeCapture(amplitude: 0.001), routed: true
        ) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await rig.clock.run(
                    budget: TakeCoordinator.quietLiveBudget + .seconds(1),
                    stepping: .milliseconds(100)
                ) { !rig.coordinator.hasTakeInFlight })
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually(timeout: .seconds(5)) { rig.recognizer.fed >= 20 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 100).count) == 1 })
            let newest = try rig.store.takes(limit: 1).first
            #expect(newest?.finalText.contains("hello") == true)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }
}
