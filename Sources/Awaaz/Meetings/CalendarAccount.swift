import SwiftUI

// ADR 0017 D60
nonisolated struct CalendarAccount: Equatable, Identifiable, Sendable {
    enum Kind: Int, Sendable {
        case other
        case iCloud
        case onMyMac
    }

    struct Listed: Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let color: Color
    }

    let id: String
    let name: String
    let kind: Kind
    let calendars: [Listed]

    static func inOrder(_ accounts: [CalendarAccount]) -> [CalendarAccount] {
        accounts.sorted { first, second in
            first.kind == second.kind
                ? first.name.localizedStandardCompare(second.name) == .orderedAscending
                : first.kind.rawValue < second.kind.rawValue
        }
    }
}
