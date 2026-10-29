import Foundation

/// Which way the shown day last moved. The new day arrives from that side: from the left for an
/// earlier day, the side of the previous arrow, and from the right for a later one.
enum HistoryDayDirection: Int, Equatable {
    case previous = -1
    case next = 1

    /// The way from `old` to `new`; nil when they are the same moment.
    init?(from old: Date, to new: Date) {
        guard new != old else { return nil }
        self = new < old ? .previous : .next
    }

    /// The sign of the arrival offset: -1 arrives from the left, 1 from the right.
    var sign: CGFloat {
        CGFloat(rawValue)
    }
}
