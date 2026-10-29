import AwaazCore
import Foundation

/// A shorter Keep takes for that would delete takes now, waiting on its question: the choice and
/// how many takes it would delete.
struct KeepTakesQuestion: Equatable {
    let retention: TakeRetention
    let count: Int

    /// What the History tab asks before it applies the choice.
    var confirmation: AwaazConfirmation {
        let takes = count == 1 ? "1 take" : "\(count) takes"
        let title =
            switch retention.age {
            case let age?: "Delete \(takes) older than \(age)?"
            case nil: "Delete \(takes)?"
            }
        let later =
            switch retention.age {
            case let age?: "later takes go once they are \(age) old"
            case nil: "from now on each take goes once the next one lands"
            }
        return AwaazConfirmation(
            title: title,
            message:
                "Their text and audio are removed, and \(later). Your dictionary stays. This cannot be undone.",
            confirmTitle: "Delete", identifier: "settings.history.keepTakesFor.sheet")
    }
}

extension TakeRetention {
    /// The choices in the order the History tab offers them, longest first.
    static let choices: [TakeRetention] = [.forever, .thirtyDays, .sevenDays, .oneDay, .dontKeep]

    /// The segment's name.
    var title: String {
        switch self {
        case .forever: "Forever"
        case .thirtyDays: "30 days"
        case .sevenDays: "7 days"
        case .oneDay: "24 hours"
        case .dontKeep: "Don't keep"
        }
    }

    /// The window as a question names it, nil for Forever and Don't keep.
    var age: String? {
        switch self {
        case .forever, .dontKeep: nil
        case .thirtyDays: "30 days"
        case .sevenDays: "7 days"
        case .oneDay: "24 hours"
        }
    }

    /// What the choice does, under the History tab's row and on the Privacy page.
    var summary: String {
        switch self {
        case .forever: "Takes and their audio stay until you delete them."
        case .thirtyDays, .sevenDays, .oneDay:
            "Takes older than \(age ?? title) are deleted with their audio."
        case .dontKeep:
            "Each take is deleted once the next one lands, and the last one at quit."
        }
    }
}
