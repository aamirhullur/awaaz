import Foundation

/// What the pill says when learning from fixes has something to tell: the words it added, what
/// an undo of them did, or a rule whose output the person corrected. A value the pill draws; `FixLearning` makes it and handles its
/// one button.
struct PreviewNotice: Equatable {
    /// The symbol that leads the caption row.
    enum Symbol: Equatable {
        /// The dictionary: something was added, or a rule is in question.
        case dictionary
        /// Done: something was removed.
        case done
    }

    /// One change on the top line: the words that were pasted, struck through, and the words
    /// the person wrote over them.
    struct Change: Equatable {
        let old: String
        let new: String
    }

    /// The changes on the top line; empty when the notice is a pill or asks a question.
    var changes: [Change] = []
    /// A question on the top line in place of changes.
    var question: String?
    var caption: String
    var symbol: Symbol
    /// The button's label; nil when there is none.
    var action: String?
    /// Whether Control Option Z is shown beside the button: only while the notice owns it.
    var showsKeys = false
    /// Whether the one-time lines about what is read and where to turn it off follow the row.
    var showsFirstTimeLines = false
    /// How long it stays, paused while the pointer is on it.
    var hold: Duration
    /// What VoiceOver hears when it arrives.
    var announcement: String

    /// The one-time lines the first notice ever carries, since learning is on by default.
    static let firstTimeLines = [
        "After a paste, awaaz reads that text in that field until you send it.",
        "That is how it learns from your fixes. Turn it off in Settings.",
    ]

    /// How long a notice with words added stays, and one that asks about a rule.
    static let addedHold: Duration = .milliseconds(4500)
    /// How long the pill after an undo stays when it offers Put back, or says which rule is back.
    static let putBackHold: Duration = .seconds(3)
    /// How long the pill after an undo stays when there is nothing more to do.
    static let removedHold: Duration = .milliseconds(1500)
    /// The shortest a notice with a button stays while VoiceOver runs, so it can be heard out
    /// and answered.
    static let voiceOverHold: Duration = .seconds(10)

    /// Words were added to the dictionary from the fixes to one message, in one take or several
    /// (1A, 1B, 1C). `ownsKeys` is whether Control Option Z undoes them, which holds while no
    /// paste is newer than the message's takes.
    static func added(_ changes: [Change], ownsKeys: Bool, firstEver: Bool) -> PreviewNotice {
        let written = changes.map(\.new)
        let caption =
            changes.count == 1
            ? "Added to your dictionary" : "\(changes.count) words added to your dictionary"
        let key = ownsKeys ? " Undo with Control Option Z." : ""
        return PreviewNotice(
            changes: changes, caption: caption, symbol: .dictionary, action: "Undo",
            showsKeys: ownsKeys, showsFirstTimeLines: firstEver, hold: addedHold,
            announcement: "\(listed(written)) added to your dictionary.\(key)")
    }

    /// The pill after Undo when the fixed words are provably still where they were (1D).
    static func removed(puttingBack old: String) -> PreviewNotice {
        PreviewNotice(
            caption: "Removed from your dictionary", symbol: .done,
            action: "Put back \"\(old)\"", hold: putBackHold,
            announcement: "Removed from your dictionary")
    }

    /// The pill after Undo when there is nothing to put back (1E).
    static let removed = PreviewNotice(
        caption: "Removed from your dictionary", symbol: .done, hold: removedHold,
        announcement: "Removed from your dictionary")

    /// The pill after Undo when the rule had replaced a learned one, now back (1F).
    static func ruleBack(heard: String, written: String) -> PreviewNotice {
        let caption = "Removed. \(heard) is written as \(written) again."
        return PreviewNotice(
            caption: caption, symbol: .done, hold: putBackHold, announcement: caption)
    }

    /// The pill after the second Undo of the same pair, which never learns it again (1G).
    static let undoneTwice = PreviewNotice(
        caption: "Removed. Undone twice, so it will not be learned again.", symbol: .done,
        hold: putBackHold, announcement: "Removed. Undone twice, so it will not be learned again.")

    /// The person corrected what a rule wrote: the question whether to remove it (1J). No keys:
    /// removing a rule is never one keystroke away.
    static func misfire(written: String, rule: String) -> PreviewNotice {
        let question = "Your dictionary wrote \(written). Remove that rule?"
        return PreviewNotice(
            question: question, caption: rule, symbol: .dictionary, action: "Remove",
            hold: addedHold, announcement: "\(question) \(rule).")
    }

    /// The notice as VoiceOver needs it: one with a button stays at least `voiceOverHold`.
    func forVoiceOver(_ running: Bool) -> PreviewNotice {
        guard running, action != nil else { return self }
        var notice = self
        notice.hold = max(hold, Self.voiceOverHold)
        return notice
    }

    /// "Aedne", "Aedne and Postgres", "Aedne, Postgres and GRDB".
    private static func listed(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }
}
