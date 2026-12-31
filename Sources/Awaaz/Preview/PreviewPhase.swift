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
    static let carryMissedCaption = "That was not a text box. Still copied."
    static let carryMissedHold: Duration = .milliseconds(1500)
    static let carryDuration: Duration = .seconds(10)
    static let notCopiedCaption = "The text could not be copied"
    static let nothingToCopyCaption = "Nothing to copy"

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
        if lapse.endedByItself { return .error("The microphone went away. Nothing was heard.") }
        return lapse.missedWords
            ? .error("The microphone fell silent. Nothing was heard.") : .nothingHeard
    }

    static func delivered(_ delivery: Delivery, after lapse: Lapse = Lapse()) -> PreviewPhase {
        if !lapse.isNone { return .error(caption(for: lapse, delivery)) }
        return switch delivery {
        case .refused: .error(passwordFieldCaption)
        case .rejected: .error(notCopiedCaption)
        case .clipboard: .clipboardFallback
        case .carried: .carrying
        case .landed(let landing): .landed(landing)
        case .pasted, .held: .inserted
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

    private struct Look {
        let caption: String
        let indicator: PreviewIndicator
        var hold: Duration?
        var announcement: String?
    }

    private static func outcome(
        _ caption: String, _ indicator: PreviewIndicator, for hold: Duration
    ) -> Look {
        Look(caption: caption, indicator: indicator, hold: hold, announcement: caption)
    }

    private var look: Look {
        switch self {
        case .idle: Look(caption: "", indicator: .trace(.live))
        // ADR 0011 D394
        case .armed: Look(caption: "Listening", indicator: .trace(.live))
        case .listening:
            Look(caption: "Listening", indicator: .trace(.live), announcement: "Listening")
        case .finalizing, .writing: Look(caption: "Writing", indicator: .trace(.draining))
        case .nothingHeard:
            Look(
                caption: "Nothing heard", indicator: .trace(.resting),
                hold: Brand.Timing.nothingHeardHold)
        case .inserted: Self.outcome("Inserted", .inserted, for: Brand.Timing.insertedHold)
        case .undone: Self.outcome("Undone", .inserted, for: Brand.Timing.insertedHold)
        case .copied: Self.outcome("Copied", .clipboard, for: Brand.Timing.insertedHold)
        // ADR 0011 D272
        case .landed(let landing):
            Self.outcome(landing.caption, .inserted, for: Brand.Timing.clipboardHold)
        // ADR 0011 D273
        case .carrying:
            Self.outcome(
                "Copied. Click a text box, or press Cmd-V.", .countdown,
                for: Self.carryDuration + .seconds(1))
        case .carryMissed:
            Self.outcome(Self.carryMissedCaption, .countdown, for: Self.carryMissedHold)
        case .leftOnClipboard:
            Self.outcome("Copied, paste with Cmd-V", .clipboard, for: Brand.Timing.clipboardHold)
        case .clipboardFallback:
            Look(
                caption: "Copied to clipboard. No text field was focused.", indicator: .clipboard,
                hold: Brand.Timing.clipboardHold, announcement: "Copied to clipboard")
        case .error(let message): Self.outcome(message, .error, for: Brand.Timing.errorHold)
        case .notice(let notice):
            Look(
                caption: notice.caption, indicator: .inserted, hold: notice.hold,
                announcement: notice.announcement)
        }
    }

    func caption(rawMode: Bool) -> String {
        rawMode && (self == .finalizing || self == .writing) ? "Inserting" : look.caption
    }

    var indicator: PreviewIndicator { look.indicator }
    var hold: Duration? { look.hold }
    var announcement: String? { look.announcement }

    // ADR 0011 D392
    func hold(dispatching: Bool) -> Duration? {
        self == .inserted && dispatching ? Brand.Timing.dispatchHold : hold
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
}
