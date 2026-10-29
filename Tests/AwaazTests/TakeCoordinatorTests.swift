import AwaazCore
import Foundation
import Testing

@testable import Awaaz

@Suite struct TakeCoordinatorTests {
    static let field = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 3)
    static let password = FocusSnapshot(
        pid: 42, role: "AXTextField", isEditable: true, isSecure: true, caret: 7)

    @Test func aSelectionInAnOrdinaryFieldRewrites() {
        let context = TakeContext(focus: Self.field, selection: "make it shorter")
        #expect(
            TakeCoordinator.mode(for: context, rawShortcutHeld: false)
                == .rewrite(selection: "make it shorter"))
    }

    @Test(arguments: [false, true])
    func aSecureFocusNeverRewrites(rawShortcutHeld: Bool) {
        let context = TakeContext(focus: Self.password, selection: "hunter2")
        let mode = TakeCoordinator.mode(for: context, rawShortcutHeld: rawShortcutHeld)
        #expect(mode == (rawShortcutHeld ? .raw : .dictate))
    }

    @Test func theRawShortcutWinsOverASelection() {
        let context = TakeContext(focus: Self.field, selection: "make it shorter")
        #expect(TakeCoordinator.mode(for: context, rawShortcutHeld: true) == .raw)
    }

    @Test(arguments: [nil, ""] as [String?])
    func noSelectionDictates(selection: String?) {
        let context = TakeContext(focus: Self.field, selection: selection)
        #expect(TakeCoordinator.mode(for: context, rawShortcutHeld: false) == .dictate)
    }

    /// A take, 2026-10-26: streaming showed "Avvon", the dictionary made it ayvon in the
    /// preview, and the whole-take pass pasted "evan".
    @Test func theLiveTextIsKeptWhenTheWholeTakePassHeardOtherwise() {
        #expect(
            TakeCoordinator.liveText(
                "Check out Avvon files cloud.md. ", raw: "Check out evan files cloud.md.")
                == "Check out Avvon files cloud.md.")
        #expect(TakeCoordinator.liveText("Merge it. ", raw: "Merge it.") == nil)
        #expect(TakeCoordinator.liveText("  ", raw: "Merge it.") == nil)
    }

    @Test func aTakeIsStuckOnlyWellAfterItsRelease() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let limit = TakeCoordinator.stuckAfter.seconds
        #expect(!TakeCoordinator.isStuck(releasedAt: nil, now: now))
        #expect(!TakeCoordinator.isStuck(releasedAt: now.addingTimeInterval(-limit + 1), now: now))
        #expect(TakeCoordinator.isStuck(releasedAt: now.addingTimeInterval(-limit - 1), now: now))
        #expect(TakeCoordinator.stuckAfter > TakeCoordinator.writerBudget)
    }

    @Test(
        "a lock press starts, replaces its own tap's take, or is dropped while paused",
        arguments: [
            (false, false, false, TakeCoordinator.LockStart.start),
            (false, true, false, .start),
            (true, true, false, .replaceTapTake),
            (true, false, false, .start),
            (false, false, true, .ignore),
            (true, true, true, .ignore),
        ])
    func lockStart(
        inFlight: Bool, inFlightIsTapTake: Bool, isPaused: Bool,
        expected: TakeCoordinator.LockStart
    ) {
        #expect(
            TakeCoordinator.lockStart(
                inFlight: inFlight, inFlightIsTapTake: inFlightIsTapTake, isPaused: isPaused)
                == expected)
    }

    @Test func aLockedTakeStopsItselfAfterTenMinutes() {
        #expect(TakeCoordinator.lockLimit == .seconds(600))
    }

    @Test func theLockedHintNamesTheChosenKey() {
        #expect(Settings.Hotkey.fnGlobe.lockHint == "Tap Fn to stop")
        #expect(Settings.Hotkey.rightOption.lockHint == "Tap Right Option to stop")
    }
}
