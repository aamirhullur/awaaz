import AwaazCore
import Foundation

struct KeepTakesQuestion: Hashable, Identifiable {
    let retention: TakeRetention
    let count: Int

    var id: Self { self }

    var confirmation: AwaazConfirmation {
        let takes = count == 1 ? "1 take" : "\(count) takes"
        let older = retention.age.map { " older than \($0)" } ?? ""
        let later =
            retention.age.map { "later takes go once they are \($0) old" }
            ?? "from now on each take goes once the next one lands"
        return AwaazConfirmation(
            title: "Delete \(takes)\(older)?",
            message:
                "Their text and audio are removed, and \(later). Your dictionary stays. This cannot be undone.",
            confirmTitle: "Delete", identifier: "settings.history.keepTakesFor.sheet")
    }
}

extension TakeRetention {
    static let choices: [TakeRetention] = [.forever, .thirtyDays, .sevenDays, .oneDay, .dontKeep]

    var title: String {
        age ?? (self == .forever ? "Forever" : "Don't keep")
    }

    var age: String? {
        switch self {
        case .forever, .dontKeep: nil
        case .thirtyDays: "30 days"
        case .sevenDays: "7 days"
        case .oneDay: "24 hours"
        }
    }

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
