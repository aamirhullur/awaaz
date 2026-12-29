import AwaazCore
import AwaazInsert

enum PreviewPhase: Equatable {
    case idle
    case armed
    case listening
    case finalizing
    case writing
    case inserted
    case landed(Landing)
    case carrying
    case carryMissed
    case leftOnClipboard
    case clipboardFallback
    case nothingHeard
    case undone
    case copied
    case error(String)
    case notice(PreviewNotice)

    // ADR 0005 D9
    static let passwordFieldCaption = "Not inserted. The focused field is a password field."
    static let nothingToUndoCaption = "Nothing to undo"
    static let undoRefusedCaption = "Could not undo. The text has changed."
    // ADR 0001 D78
    static let undoWaitsCaption = "Not undone. A take is still running."
    static let carryingCaption = "Copied. Click a text box, or press Cmd-V."
    static let carryMissedCaption = "That was not a text box. Still copied."
    static let carryMissedHold: Duration = .milliseconds(1500)
    static let carryDuration: Duration = .seconds(10)
    static let notCopiedCaption = "The text could not be copied"
    static let nothingToCopyCaption = "Nothing to copy"
    static let cutShortUnheardCaption = "The microphone went away. Nothing was heard."
    static let silentUnheardCaption = "The microphone fell silent. Nothing was heard."

    static func afterUndo(_ outcome: UndoOutcome) -> PreviewPhase {
        switch outcome {
        case .undone: .undone
        case .nothingToUndo: .error(nothingToUndoCaption)
        case .refused: .error(undoRefusedCaption)
        }
    }

    // ADR 0001 D82
    struct Lapse: Equatable {
        var endedByItself = false
        var missedWords = false

        var isNone: Bool { !endedByItself && !missedWords }
    }

    static func unheard(after lapse: Lapse) -> PreviewPhase {
        if lapse.endedByItself { return .error(cutShortUnheardCaption) }
        return lapse.missedWords ? .error(silentUnheardCaption) : .nothingHeard
    }

    static func delivered(_ delivery: Delivery, after lapse: Lapse = Lapse()) -> PreviewPhase {
        if !lapse.isNone { return .error(caption(for: lapse, delivery)) }
        return switch delivery {
        case .refused: .error(passwordFieldCaption)
        case .rejected: .error(notCopiedCaption)
        case .clipboard: .clipboardFallback
        case .carried: .carrying
        case .landed(let landing): .landed(landing)
        case .pasted: .inserted
        case .held: .inserted
        }
    }

    private static func caption(for lapse: Lapse, _ delivery: Delivery) -> String {
        let (reason, words, verb) =
            switch (lapse.endedByItself, lapse.missedWords) {
            // ADR 0001 D81
            case (true, false): ("The microphone went away.", "Your words", "are")
            // ADR 0001 D82
            case (true, true): ("The microphone went away.", "What was heard", "is")
            case (false, _): ("Some words were not heard.", "The rest", "is")
            }
        let ending =
            switch delivery {
            case .refused: "Not inserted in a password field."
            case .rejected: "\(words) could not be copied."
            case .clipboard, .carried: "\(words) \(verb) copied."
            case .landed, .pasted, .held: "\(words) \(verb) inserted."
            }
        return "\(reason) \(ending)"
    }

    func caption(rawMode: Bool) -> String {
        switch self {
        case .idle: ""
        // ADR 0011 D394
        case .armed, .listening: "Listening"
        case .finalizing, .writing: rawMode ? "Inserting" : "Writing"
        case .inserted: "Inserted"
        case .landed(let landing): landing.caption
        case .carrying: Self.carryingCaption
        case .carryMissed: Self.carryMissedCaption
        case .leftOnClipboard: "Copied, paste with Cmd-V"
        case .clipboardFallback: "Copied to clipboard. No text field was focused."
        case .nothingHeard: "Nothing heard"
        case .undone: "Undone"
        case .copied: "Copied"
        case .error(let message): message
        case .notice(let notice): notice.caption
        }
    }

    var dispatches: Bool {
        switch self {
        case .inserted, .landed: true
        default: false
        }
    }

    var isCarrying: Bool {
        self == .carrying || self == .carryMissed
    }

    var notice: PreviewNotice? {
        if case .notice(let notice) = self { notice } else { nil }
    }

    var indicator: PreviewIndicator {
        switch self {
        case .idle, .armed, .listening: .trace(.live)
        case .finalizing, .writing: .trace(.draining)
        case .nothingHeard: .trace(.resting)
        case .inserted, .landed, .undone, .notice: .inserted
        case .clipboardFallback, .copied, .leftOnClipboard: .clipboard
        case .carrying, .carryMissed: .countdown
        case .error: .error
        }
    }

    var hold: Duration? {
        switch self {
        case .inserted, .undone, .copied: Brand.Timing.insertedHold
        // ADR 0011 D272
        case .landed: Brand.Timing.clipboardHold
        // ADR 0011 D273
        case .carrying: Self.carryDuration + .seconds(1)
        case .carryMissed: Self.carryMissedHold
        case .clipboardFallback, .leftOnClipboard: Brand.Timing.clipboardHold
        case .nothingHeard: Brand.Timing.nothingHeardHold
        case .error: Brand.Timing.errorHold
        case .notice(let notice): notice.hold
        case .idle, .armed, .listening, .finalizing, .writing: nil
        }
    }

    // ADR 0011 D392
    func hold(dispatching: Bool) -> Duration? {
        self == .inserted && dispatching ? Brand.Timing.dispatchHold : hold
    }

    var announcement: String? {
        switch self {
        case .listening: "Listening"
        case .inserted: "Inserted"
        case .undone: "Undone"
        case .copied: "Copied"
        case .clipboardFallback: "Copied to clipboard"
        case .landed, .carrying, .carryMissed, .leftOnClipboard, .error:
            caption(rawMode: false)
        case .notice(let notice): notice.announcement
        case .idle, .armed, .finalizing, .writing, .nothingHeard: nil
        }
    }
}
