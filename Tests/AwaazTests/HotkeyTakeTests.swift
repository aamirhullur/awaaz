import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0004 D59
@MainActor @Suite struct HotkeyTakeTests {
    // ADR 0013 D231
    static let hotkey = Hotkey.modifierKeys([.rightControl])

    // ADR 0013 D406
    final class Announcements {
        var said: [String] = []
    }

    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let announcements: Announcements
        let key: PostedHotkey
        let recognizer: FakeRecognizer
        let vocabulary: VocabularyModel
        let store: TakeStore
        let custody: InMemoryKeyCustody
        let clock: TestClock
        let pastes: PasteLog
        let waits: Waits

        // ADR 0013 D432
        func wait(for leftovers: Leftovers) {
            waits.leftovers.append(leftovers)
        }

        var showsLockBadge: Bool {
            preview.isShown && preview.showsLockBadge
        }

        // ADR 0004 D60
        var showsLockedTake: Bool {
            showsLockBadge && key.watchesKeys
        }

        var isAtRest: Bool {
            !coordinator.hasTakeInFlight && !key.watchesKeys && !showsLockBadge
        }

        func storedTakes(cancelled: Bool = false) -> Int {
            (try? store.takes(limit: 10).count { $0.cancelled == cancelled }) ?? -1
        }
    }

    func withRig(
        recognizer: FakeRecognizer = FakeRecognizer(
            takes: Array(repeating: "hello there", count: 6)),
        locale: Locale = Locale(identifier: "en_US"),
        pieces: (any PieceHearing)? = nil, keyboard: KeyboardFocus? = nil,
        accessibility: any AccessibilityReading = FakeAccessibility(),
        clock: TestClock = TestClock(),
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-hotkey-take-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        let waits = Waits()
        do {
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: directory, custody: custody)
            let key = PostedHotkey(hotkey: Self.hotkey)
            let pastes = PasteLog()
            defer {
                recognizer.endSlowFinishes()
                clock.stop()
            }
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.capture = FakeCapture()
            parts.recognizer = recognizer
            parts.pieces = pieces ?? recognizer
            parts.otherAudio = FakeOtherAudio(playing: nil)
            parts.focus = FakeFocus()
            parts.accessibility = accessibility
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                if let keyboard {
                    Paster(
                        events: keyboard, pasteboard: pastes, restoreDelay: .milliseconds(1),
                        writes: $0
                    )
                } else {
                    Paster(
                        events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1),
                        writes: $0)
                }
            }
            parts.rawShortcutHeld = { false }
            parts.hotkey = { _, _ in key }
            parts.clock = clock
            let preview = PreviewModel()
            let announcements = Announcements()
            preview.announce = { announcements.said.append($0) }
            let vocabulary = VocabularyModel()
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(),
                vocabulary: vocabulary,
                settings: Settings(
                    hotkey: Self.hotkey, locale: locale, saveAudio: false,
                    learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            coordinator.startHotkey()
            defer { coordinator.stopHotkey() }
            try #require(key.isActive)
            let rig = Rig(
                coordinator: coordinator, preview: preview, announcements: announcements, key: key,
                recognizer: recognizer, vocabulary: vocabulary, store: store, custody: custody,
                clock: clock, pastes: pastes, waits: waits)
            try await body(rig)
            #expect(await eventually { rig.isAtRest })
        }
        // ADR 0013 D430
        #expect(
            await eventually { leftovers.gone && waits.gone },
            "outlived the test: \(leftovers) \(waits)")
    }

    // ADR 0004 D61
    func doubleTap(_ key: PostedHotkey, at time: TimeInterval) {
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

    // ADR 0008 D143
    @Test(arguments: [
        ("en_GB", "um the the plan is set", "the plan is set"),
        ("de_DE", "dass er er kommt", "dass er er kommt"),
    ])
    func aTakeIsCleanedOnlyInEnglish(locale: String, heard: String, landed: String) async throws {
        try await withRig(
            recognizer: FakeRecognizer(takes: [heard]), locale: Locale(identifier: locale)
        ) { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.key.tap(at: 5)
            #expect(await eventually { rig.storedTakes() == 1 })
            let pasted = try #require(rig.pastes.texts.last)
            #expect(pasted.trimmingCharacters(in: .whitespaces).lowercased() == landed)
        }
    }

    // ADR 0004 D62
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

    // ADR 0004 D63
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

    // ADR 0001 D83
    @Test func escapeDuringAHeldTakeKeepsItUnpasted() async throws {
        try await withRig { rig in
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 1)
            rig.key.release(at: 1.1)
            #expect(await eventually { rig.isAtRest })
            let takes = try rig.store.takes(limit: 10)
            let kept = try #require(takes.first)
            #expect(takes.count == 1)
            #expect(kept.cancelled)
            #expect(kept.rawText == "hello there")
            #expect(kept.receipt == nil)
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.isEmpty)
            rig.key.press(at: 5)
            #expect(await eventually { rig.recognizer.sessionsStarted == 2 })
            #expect(await eventually { rig.preview.isShown })
            rig.key.release(at: 6)
            #expect(await eventually { rig.storedTakes() == 1 })
        }
    }

    // ADR 0001 D83
    @Test func escapeHidesThePillBeforeTheTakeIsSaved() async throws {
        let recognizer = FakeRecognizer(takes: ["hello there"], finishHangs: true)
        try await withRig(recognizer: recognizer) { rig in
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 1)
            rig.key.release(at: 1.1)
            #expect(await eventually { rig.recognizer.finishesWaiting == 1 })
            #expect(rig.preview.phase == .idle)
            #expect(rig.coordinator.activity == .idle)
            #expect(rig.storedTakes(cancelled: true) == 0)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.liveBudget + .seconds(1)) {
                    rig.storedTakes(cancelled: true) == 1
                })
        }
    }

    // ADR 0001 D83
    @Test func anotherKeyMidSentenceKeepsTheTakeUnpasted() async throws {
        try await withRig { rig in
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.key.key(8, at: 1)
            rig.key.release(at: 1.1)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes(cancelled: true) == 1)
            #expect(rig.pastes.strokes == 0)
        }
    }

    // ADR 0001 D83
    @Test func escapeOverSilenceStoresNothing() async throws {
        try await withRig(recognizer: FakeRecognizer(takes: [""])) { rig in
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 1)
            rig.key.release(at: 1.1)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
            #expect(rig.storedTakes(cancelled: true) == 0)
        }
    }

    // ADR 0004 D64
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

    // ADR 0004 D65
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

    // ADR 0004 D66
    @Test func escapeEndsATakeLockedThroughABurst() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            #expect(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 10 })
            rig.key.key(53, at: 5)
            doubleTap(rig.key, at: 5.05)
            try #require(await eventually { rig.showsLockedTake && rig.recognizer.fed >= 20 })
            rig.key.key(53, at: 10)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
            #expect(rig.pastes.strokes == 0)
        }
    }

    // ADR 0004 D48
    // ADR 0004 D67
    @Test func escapeRightAfterADoubleTapTheAppHasNotReadCancelsTheLockedTake() async throws {
        try await withRig { rig in
            doubleTap(rig.key, at: 0)
            rig.key.key(53, at: 0.3)
            try #require(await eventually { rig.key.appReadEveryPress })
            #expect(await eventually { rig.isAtRest })
            #expect(rig.storedTakes() == 0)
        }
    }

    // ADR 0004 D68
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
