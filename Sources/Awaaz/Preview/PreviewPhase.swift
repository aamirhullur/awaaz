import AwaazCore
import AwaazInsert

/// The stage of a take the preview panel is showing.
enum PreviewPhase: Equatable {
    case idle
    case armed
    case listening
    case finalizing
    case writing
    case inserted
    /// Pasted into a field found with nothing focused.
    case landed(Landing)
    /// The take waits on the clipboard for a click into a text field.
    case carrying
    /// A click while carrying found no text box; the take is still carried.
    case carryMissed
    /// A carried take was not dropped: Escape, or its time ran out.
    case leftOnClipboard
    case clipboardFallback
    case writerTimedOut
    case nothingHeard
    /// Undo Last Take removed the last paste.
    case undone
    /// Copy Last Take put the last take's text on the clipboard.
    case copied
    case error(String)
    /// Learning from fixes has something to tell, drawn as the notice in place of the card.
    case notice(PreviewNotice)

    /// The caption when a take ends in a password field, where nothing is pasted or copied.
    static let passwordFieldCaption = "Not inserted. The focused field is a password field."
    /// The caption when Undo Last Take has no paste to remove.
    static let nothingToUndoCaption = "Nothing to undo"
    /// The caption when the last paste could not be proven still there, or the field refused.
    static let undoRefusedCaption = "Could not undo. The text has changed."
    /// The caption while a take is carried.
    static let carryingCaption = "Copied. Click a text box, or press Cmd-V."
    /// The caption for a moment after a click while carrying found no text box.
    static let carryMissedCaption = "That was not a text box. Still copied."
    /// How long the miss caption shows before the carrying caption comes back.
    static let carryMissedHold: Duration = .milliseconds(1500)
    /// How long a take is carried before it is left on the clipboard.
    static let carryDuration: Duration = .seconds(10)
    /// The caption when the pasteboard refused the text, so it was neither pasted nor copied.
    static let notCopiedCaption = "The text could not be copied"
    /// The caption when Copy Last Take has no take to copy.
    static let nothingToCopyCaption = "Nothing to copy"

    /// The pill an undo ends on: Undone, or an error that says why nothing was touched.
    static func afterUndo(_ outcome: UndoOutcome) -> PreviewPhase {
        switch outcome {
        case .undone: .undone
        case .nothingToUndo: .error(nothingToUndoCaption)
        case .refused: .error(undoRefusedCaption)
        }
    }

    /// The state a take ends on once its text is delivered. A refusal shows as an error, in the
    /// danger colour for the error hold.
    static func delivered(_ delivery: Delivery, writerTimedOut: Bool) -> PreviewPhase {
        switch delivery {
        case .refused: .error(passwordFieldCaption)
        case .rejected: .error(notCopiedCaption)
        case .clipboard: .clipboardFallback
        case .carried: .carrying
        case .landed(let landing): writerTimedOut ? .writerTimedOut : .landed(landing)
        case .pasted: writerTimedOut ? .writerTimedOut : .inserted
        case .held: .inserted
        }
    }

    /// The caption row text; raw mode says Inserting where dictation says Writing.
    func caption(rawMode: Bool) -> String {
        switch self {
        case .idle: ""
        case .armed, .listening: "Listening"
        case .finalizing, .writing: rawMode ? "Inserting" : "Writing"
        case .inserted: "Inserted"
        case .landed(let landing): landing.caption
        case .carrying: Self.carryingCaption
        case .carryMissed: Self.carryMissedCaption
        case .leftOnClipboard: "Copied, paste with Cmd-V"
        case .clipboardFallback: "Copied to clipboard. No text field was focused."
        case .writerTimedOut: "Inserted the raw transcript. The writer timed out."
        case .nothingHeard: "Nothing heard"
        case .undone: "Undone"
        case .copied: "Copied"
        case .error(let message): message
        case .notice(let notice): notice.caption
        }
    }

    /// Whether the panel leaves toward where the text went once the hold ends: a paste.
    var dispatches: Bool {
        switch self {
        case .inserted, .landed: true
        default: false
        }
    }

    /// Whether a take is carried on the card: waiting for a click, or just after one missed.
    var isCarrying: Bool {
        self == .carrying || self == .carryMissed
    }

    /// The notice on screen, if this is one.
    var notice: PreviewNotice? {
        if case .notice(let notice) = self { notice } else { nil }
    }

    /// What sits in the leading slot of the caption row.
    var indicator: PreviewIndicator {
        switch self {
        case .idle, .armed, .listening: .trace(.live)
        case .finalizing, .writing: .trace(.draining)
        case .nothingHeard: .trace(.resting)
        case .inserted, .landed, .writerTimedOut, .undone, .notice: .inserted
        case .clipboardFallback, .copied, .leftOnClipboard: .clipboard
        case .carrying, .carryMissed: .countdown
        case .error: .error
        }
    }

    /// How long a terminal state stays before the panel hides itself; nil for the working states.
    var hold: Duration? {
        switch self {
        case .inserted, .undone, .copied: Brand.Timing.insertedHold
        // Long enough to read where it went.
        case .landed: Brand.Timing.clipboardHold
        // The carry ends the state itself; the hold only outlasts it in case it never does.
        case .carrying: Self.carryDuration + .seconds(1)
        case .carryMissed: Self.carryMissedHold
        case .clipboardFallback, .writerTimedOut, .leftOnClipboard: Brand.Timing.clipboardHold
        case .nothingHeard: Brand.Timing.nothingHeardHold
        case .error: Brand.Timing.errorHold
        case .notice(let notice): notice.hold
        case .idle, .armed, .listening, .finalizing, .writing: nil
        }
    }

    /// What VoiceOver hears when this state arrives; nil for the silent transitions.
    var announcement: String? {
        switch self {
        case .listening: "Listening"
        case .inserted: "Inserted"
        case .undone: "Undone"
        case .copied: "Copied"
        case .clipboardFallback: "Copied to clipboard"
        case .landed, .carrying, .carryMissed, .leftOnClipboard, .writerTimedOut, .error:
            caption(rawMode: false)
        case .notice(let notice): notice.announcement
        case .idle, .armed, .finalizing, .writing, .nothingHeard: nil
        }
    }
}
