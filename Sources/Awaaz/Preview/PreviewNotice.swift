import Foundation

// ADR 0011 D252
struct PreviewNotice: Equatable {
    enum Symbol: Equatable {
        case dictionary
        case done
        // ADR 0011 D403
        case tookOut
    }

    struct Change: Equatable {
        let old: String
        let new: String
    }

    var changes: [Change] = []
    var question: String?
    var caption: String
    // ADR 0011 D403
    var crossesOutCaption = false
    var others = 0
    var symbol: Symbol
    var action: String?
    var showsKeys = false
    var showsFirstTimeLines = false
    var hold: Duration
    var announcement: String

    // ADR 0009 D66
    static let firstTimeLines = [
        "After a paste, awaaz reads that text in that field until you send it.",
        "That is how it learns from your fixes. Turn it off in Settings.",
    ]

    static let addedHold: Duration = .milliseconds(4500)
    static let putBackHold: Duration = .seconds(3)
    static let removedHold: Duration = .milliseconds(1500)
    // ADR 0011 D253
    static let voiceOverHold: Duration = .seconds(10)

    // ADR 0009 D67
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

    static func removed(puttingBack old: String) -> PreviewNotice {
        PreviewNotice(
            caption: "Removed from your dictionary", symbol: .done,
            action: "Put back \"\(old)\"", hold: putBackHold,
            announcement: "Removed from your dictionary")
    }

    static let removed = PreviewNotice(
        caption: "Removed from your dictionary", symbol: .done, hold: removedHold,
        announcement: "Removed from your dictionary")

    static func ruleBack(heard: String, written: String) -> PreviewNotice {
        let caption = "Removed. \(heard) is written as \(written) again."
        return PreviewNotice(
            caption: caption, symbol: .done, hold: putBackHold, announcement: caption)
    }

    static let undoneTwice = PreviewNotice(
        caption: "Removed. Undone twice, so it will not be learned again.", symbol: .done,
        hold: putBackHold, announcement: "Removed. Undone twice, so it will not be learned again.")

    // ADR 0009 D68
    static func misfire(written: String, rule: String) -> PreviewNotice {
        let question = "Your dictionary wrote \(written). Remove that rule?"
        return PreviewNotice(
            question: question, caption: rule, symbol: .dictionary, action: "Remove",
            hold: addedHold, announcement: "\(question) \(rule).")
    }

    // ADR 0011 D403
    static func tookOut(_ words: [String], ownsKeys: Bool) -> PreviewNotice {
        let longest = words.max { $0.count < $1.count } ?? ""
        let others = max(0, words.count - 1)
        let more = others == 0 ? "" : " and \(others) more"
        let key = ownsKeys ? " Put it back with Control Option Z." : ""
        return PreviewNotice(
            caption: longest, crossesOutCaption: true, others: others, symbol: .tookOut,
            action: "Put it back", showsKeys: ownsKeys, hold: addedHold,
            announcement: "Took out \"\(longest)\"\(more).\(key)")
    }

    static let wordsBack = PreviewNotice(
        caption: "Put back, word for word", symbol: .done, hold: removedHold,
        announcement: "Put back, word for word")

    func forVoiceOver(_ running: Bool) -> PreviewNotice {
        guard running, action != nil else { return self }
        var notice = self
        notice.hold = max(hold, Self.voiceOverHold)
        return notice
    }

    private static func listed(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }
}
