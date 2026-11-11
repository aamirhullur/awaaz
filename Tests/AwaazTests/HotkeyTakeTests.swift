import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

/// The real hotkey decoder and the take coordinator together, as the running app wires them:
/// key events are decoded at once and reach the app later, so a burst of keys runs the decoder
/// ahead of the app. Each test posts keys the way a hand does and checks what the person sees,
/// the pill and its lock badge, and that a press always ends a locked take. The decoder's and
/// the app's tests each run alone and never saw the two disagree; a burst of Escape and a
/// double tap once left a locked take that no press could stop (2026-11-11).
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

        /// Whether the pill is on screen with its lock badge.
        var showsLockBadge: Bool {
            preview.isShown && preview.showsLockBadge
        }

        /// Whether the pill shows a locked take listening, and the decoder agrees it is locked.
        var showsLockedTake: Bool {
            showsLockBadge && key.isLocked
        }

        /// Whether nothing is left: no take in flight, no lock in the decoder, no lock badge.
        var isAtRest: Bool {
            !coordinator.hasTakeInFlight && !key.isLocked && !showsLockBadge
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
        parts.hotkey = { _, _ in key }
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
        // The app reads the key's events from a task that starts after this returns, as the
        // running app does; a key posted before then reaches no one.
        try #require(await eventually { key.isActive })
        let rig = Rig(
            coordinator: coordinator, preview: preview, key: key, recognizer: recognizer,
            store: store)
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
    /// lock reaches the decoder after it locked the second take, and must not end that one.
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
}
