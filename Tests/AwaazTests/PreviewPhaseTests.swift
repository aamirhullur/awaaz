import AwaazInsert
import Testing

@testable import Awaaz

@Suite struct PreviewPhaseTests {
    @Test func aRefusalEndsOnThePasswordFieldCaptionAsAnError() {
        let phase = PreviewPhase.delivered(.refused, writerTimedOut: false)
        #expect(phase == .error("Not inserted. The focused field is a password field."))
        #expect(phase.caption(rawMode: false) == PreviewPhase.passwordFieldCaption)
        #expect(phase.caption(rawMode: true) == PreviewPhase.passwordFieldCaption)
        #expect(phase.indicator == .error)
        #expect(phase.hold == Brand.Timing.errorHold)
        #expect(phase.announcement == PreviewPhase.passwordFieldCaption)
    }

    @Test(arguments: [false, true])
    func aRefusalIgnoresTheWriterTimeout(writerTimedOut: Bool) {
        #expect(
            PreviewPhase.delivered(.refused, writerTimedOut: writerTimedOut)
                == .error(PreviewPhase.passwordFieldCaption))
    }

    @Test(arguments: [false, true])
    func theClipboardFallbackWinsOverTheWriterTimeout(writerTimedOut: Bool) {
        #expect(
            PreviewPhase.delivered(.clipboard, writerTimedOut: writerTimedOut)
                == .clipboardFallback)
    }

    @Test func aPasteEndsInsertedOrOnTheTimeoutCaption() {
        #expect(PreviewPhase.delivered(.pasted, writerTimedOut: false) == .inserted)
        #expect(PreviewPhase.delivered(.pasted, writerTimedOut: true) == .writerTimedOut)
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
