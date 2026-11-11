import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

/// The hotkey tap and the take coordinator together, as the running app wires them: key events
/// become edges at once and reach the app later, so a burst of keys runs the tap ahead of the
/// app. Each test posts keys the way a hand does and checks what the person sees, the pill and
/// its lock badge, that Escape still reaches a locked take, and that a press always ends one.
/// The tap's and the app's tests each run alone and never saw the two disagree; a burst of
/// Escape and a double tap once left a locked take that no press could stop (2026-11-11).
@MainActor @Suite struct HotkeyTakeTests {
    /// A key neither Awaaz nor Awaaz Dev ships with: the test host runs as Awaaz Dev, which
    /// ignores its key while Awaaz runs on the same one, and Awaaz may be running here.
    static let hotkey = Hotkey.modifierKeys([.rightControl])

    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let key: ScriptedHotkey
        let recognizer: FakeRecognizer
        let store: TakeStore
        let clock: TestClock

        /// Whether the pill is on screen with its lock badge.
        var showsLockBadge: Bool {
            preview.isShown && preview.showsLockBadge
        }

        /// Whether the pill shows a locked take listening, and the tap lets Escape through.
        var showsLockedTake: Bool {
            showsLockBadge && key.watchesKeys
        }

        /// Whether nothing is left: no take in flight, no keystrokes watched, no lock badge.
        var isAtRest: Bool {
            !coordinator.hasTakeInFlight && !key.watchesKeys && !showsLockBadge
        }

        func storedTakes() -> Int {
            (try? store.takes(limit: 10).count) ?? -1
        }
    }

    func withRig(_ body: (Rig) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-hotkey-take-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let key = ScriptedHotkey(hotkey: Self.hotkey)
        let recognizer = FakeRecognizer(takes: Array(repeating: "hello there", count: 6))
        let pastes = PasteLog()
        let clock = TestClock()
        defer { clock.stop() }
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        parts.hotkey = { _ in key }
        parts.clock = clock
        let profiles = ProfilesModel()
        let preview = PreviewModel()
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(profiles: profiles),
            vocabulary: VocabularyModel(), profiles: profiles,
            settings: Settings(
                hotkey: Self.hotkey, locale: Locale(identifier: "en_US"), saveAudio: false,
                learnFromFixes: false),
            parts: parts)
        coordinator.store = store
        coordinator.startHotkey()
        defer { coordinator.stopHotkey() }
        try #require(key.isActive)
        let rig = Rig(
            coordinator: coordinator, preview: preview, key: key, recognizer: recognizer,
            store: store, clock: clock)
        try await body(rig)
        #expect(await eventually { rig.isAtRest })
    }

    /// A double tap at `time`: the second press locks, and its release is swallowed.
    func doubleTap(_ key: ScriptedHotkey, at time: TimeInterval) {
        key.tap(at: time)
        key.tap(at: time + 0.1)
    }

    @Test func aDoubleTapLocksAndTheNextPressStopsAndStores() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.key.tap(at: 5)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }

    @Test func escapeEndsALockedTakeAndStoresNothing() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake })
            rig.key.key(53, at: 5)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
        }
    }

    /// Escape, then a double tap before the app has read the Escape: the app's end of the first
    /// lock must not end the second.
    @Test func aLockMadeBeforeTheAppReadsEscapeStillStopsOnTheNextPress() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake })
            rig.key.key(53, at: 5)
            doubleTap(rig.key, at: 5.05)
            #expect(await eventually { rig.showsLockedTake && rig.coordinator.hasTakeInFlight })
            rig.key.tap(at: 10)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }

    /// Another key while the locking press is held abandons that take; a double tap right after,
    /// before the app has read the abandon, locks a new take that the next press stops.
    @Test func aLockMadeBeforeTheAppReadsAnAbandonStillStopsOnTheNextPress() async throws {
        try await withRig { rig in
            rig.key.tap(at: 0)
            rig.key.press(at: 0.1)
            rig.key.key(8, at: 0.12)
            rig.key.release(at: 0.15)
            doubleTap(rig.key, at: 0.2)
            #expect(await eventually { rig.showsLockedTake })
            rig.key.tap(at: 5)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }

    @Test func escapeDuringAHeldTakeStoresNothing() async throws {
        try await withRig { rig in
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 1)
            rig.key.release(at: 1.1)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
        }
    }

    /// The lock's time limit stops the take as a press would, and lets the lock go with it: the
    /// next press starts a take of its own instead of stopping one that is over.
    @Test func theLockTimeLimitEndsALockedTakeAndTheNextPressStartsANewOne() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            try #require(
                await rig.clock.run(budget: TakeCoordinator.lockLimit + .seconds(1)) {
                    rig.storedTakes() == 1
                })
            #expect(await eventually { !rig.key.watchesKeys })
            let fed = rig.recognizer.fed
            rig.key.press(at: 700)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            #expect(!rig.showsLockBadge)
            rig.key.release(at: 702)
            #expect(await eventually { rig.storedTakes() == 2 })
        }
    }

    /// A new hotkey restarts the tap during a locked take. The lock is the app's, so it outlives
    /// the tap: Escape is still watched, and a press still stops the take.
    @Test func aHotkeyChangeDuringALockedTakeStillStopsOnTheNextPress() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.coordinator.settings.hotkey = .modifierKeys([.rightControl, .rightShift])
            #expect(rig.key.isActive)
            #expect(rig.showsLockedTake)
            rig.key.tap(at: 5)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }

    /// Escape, then a double tap, in one burst the app reads late: the lock it makes from them
    /// still hears the next Escape.
    @Test func escapeEndsATakeLockedThroughABurst() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 5)
            doubleTap(rig.key, at: 5.05)
            // A second take is heard, so the app has read the burst through the new lock.
            try #require(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 20 })
            rig.key.key(53, at: 10)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
        }
    }

    /// A double tap and Escape in one burst the app reads late: the tap cannot know the second
    /// press locked, so it keeps hearing keystrokes until the app has read both, and the Escape
    /// still cancels the take it locked.
    @Test func escapeRightAfterADoubleTapTheAppHasNotReadCancelsTheLockedTake() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            rig.key.key(53, at: 0.3)
            try #require(await eventually { rig.key.appReadEveryPress })
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
        }
    }

    /// Toggling, a press locks at once. Escape and that press in one burst the app reads late:
    /// dropping the take Escape ended must not end the lock the press made.
    @Test func togglingALockMadeBeforeTheAppReadsEscapeStillStopsOnTheNextPress() async throws {
        try await withRig { rig in
            rig.coordinator.tapToggles = true
            rig.key.tap(at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 5)
            rig.key.tap(at: 5.05)
            try #require(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 20 })
            rig.key.tap(at: 10)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }
}
