import AwaazCore
import AwaazInsert
import Testing

@testable import Awaaz

@Suite struct PreviewPhaseTests {
    @Test func aRefusalEndsOnThePasswordFieldCaptionAsAnError() {
        let phase = PreviewPhase.delivered(.refused)
        #expect(phase == .error("Not inserted. The focused field is a password field."))
        #expect(phase.caption(rawMode: false) == PreviewPhase.passwordFieldCaption)
        #expect(phase.caption(rawMode: true) == PreviewPhase.passwordFieldCaption)
        #expect(phase.indicator == .error)
        #expect(phase.hold == Brand.Timing.errorHold)
        #expect(phase.announcement == PreviewPhase.passwordFieldCaption)
    }

    @Test func aClipboardDeliveryEndsOnTheClipboardFallback() {
        #expect(PreviewPhase.delivered(.clipboard) == .clipboardFallback)
    }

    @Test func aPasteEndsInserted() {
        #expect(PreviewPhase.delivered(.pasted) == .inserted)
    }

    // ADR 0001 D81
    @Test(
        arguments: [
            (Delivery.pasted, "The microphone went away. Your words are inserted."),
            (.landed(.pointed), "The microphone went away. Your words are inserted."),
            (.clipboard, "The microphone went away. Your words are copied."),
            (.rejected, "The microphone went away. Your words could not be copied."),
            (.refused, "The microphone went away. Not inserted in a password field."),
        ])
    func aTakeWhoseMicrophoneWentAwaySaysSoAndWhereItsWordsAre(
        delivery: Delivery, caption: String
    ) {
        expect(.delivered(delivery, after: .init(endedByItself: true)), says: caption)
    }

    // ADR 0001 D82
    @Test(
        arguments: [
            (Delivery.pasted, "Some words were not heard. The rest is inserted."),
            (.clipboard, "Some words were not heard. The rest is copied."),
            (.rejected, "Some words were not heard. The rest could not be copied."),
            (.refused, "Some words were not heard. Not inserted in a password field."),
        ])
    func aTakeThatMissedWordsSaysSoAndWhereTheRestIs(delivery: Delivery, caption: String) {
        expect(.delivered(delivery, after: .init(missedWords: true)), says: caption)
    }

    // ADR 0001 D82
    @Test(
        arguments: [
            (Delivery.pasted, "The microphone went away. What was heard is inserted."),
            (.clipboard, "The microphone went away. What was heard is copied."),
            (.rejected, "The microphone went away. What was heard could not be copied."),
            (.refused, "The microphone went away. Not inserted in a password field."),
        ])
    func aTakeThatEndedByItselfAndMissedWordsDoesNotClaimThemAll(
        delivery: Delivery, caption: String
    ) {
        expect(
            .delivered(delivery, after: .init(endedByItself: true, missedWords: true)),
            says: caption)
    }

    // ADR 0001 D82
    @Test func aTakeWithNoWordsSaysWhyOnlyWhenItKnows() {
        #expect(PreviewPhase.unheard(after: .init()) == .nothingHeard)
        expect(
            .unheard(after: .init(missedWords: true)),
            says: "The microphone fell silent. Nothing was heard.")
        for missedWords in [false, true] {
            expect(
                .unheard(after: .init(endedByItself: true, missedWords: missedWords)),
                says: "The microphone went away. Nothing was heard.")
        }
    }

    private func expect(_ phase: PreviewPhase, says caption: String) {
        #expect(phase.caption(rawMode: false) == caption)
        #expect(phase.announcement == caption)
        #expect(phase.indicator == .error)
        #expect(phase.hold == Brand.Timing.errorHold)
    }

    @Test func anUndoEndsOnUndoneLikeAnInsert() {
        let phase = PreviewPhase.afterUndo(.undone)
        #expect(phase == .undone)
        #expect(phase.caption(rawMode: false) == "Undone")
        #expect(phase.caption(rawMode: true) == "Undone")
        #expect(phase.indicator == .inserted)
        #expect(phase.hold == Brand.Timing.insertedHold)
        #expect(phase.announcement == "Undone")
    }

    @Test func aCopyEndsOnCopiedWithTheClipboardMark() {
        let phase = PreviewPhase.copied
        #expect(phase.caption(rawMode: false) == "Copied")
        #expect(phase.indicator == .clipboard)
        #expect(phase.hold == Brand.Timing.insertedHold)
        #expect(phase.announcement == "Copied")
    }

    @Test func aCarriedTakeCountsDownWhereTheClipboardMarkWas() {
        #expect(PreviewPhase.carrying.indicator == .countdown)
        #expect(PreviewPhase.carryMissed.indicator == .countdown)
        #expect(PreviewPhase.copied.indicator == .clipboard)
        #expect(PreviewPhase.clipboardFallback.indicator == .clipboard)
        #expect(PreviewPhase.leftOnClipboard.indicator == .clipboard)
    }

    @Test(
        arguments: [
            (UndoOutcome.nothingToUndo, "Nothing to undo"),
            (
                .refused(reason: "The pasted text is no longer where it was pasted."),
                "Could not undo. The text has changed."
            ),
        ])
    func anUndoThatTouchesNothingEndsOnAnError(outcome: UndoOutcome, caption: String) {
        let phase = PreviewPhase.afterUndo(outcome)
        #expect(phase == .error(caption))
        #expect(phase.caption(rawMode: false) == caption)
        #expect(phase.indicator == .error)
        #expect(phase.hold == Brand.Timing.errorHold)
        #expect(phase.announcement == caption)
    }
}
