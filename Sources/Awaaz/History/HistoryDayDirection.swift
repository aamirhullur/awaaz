import Foundation

// ADR 0011 D126
enum HistoryDayDirection: Int, Equatable {
    case previous = -1
    case next = 1

    init?(from old: Date, to new: Date) {
        guard new != old else { return nil }
        self = new < old ? .previous : .next
    }

    var sign: CGFloat {
        CGFloat(rawValue)
    }
}
