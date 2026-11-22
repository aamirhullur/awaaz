import Foundation

struct HistoryQuietGap: Identifiable, Equatable {
    let id: HistoryRow.ID
    let label: String

    static let minimum: Duration = .seconds(3600)

    init?(from earlier: HistoryRow, to later: HistoryRow, calendar: Calendar = .current) {
        guard calendar.isDate(earlier.startedAt, inSameDayAs: later.startedAt) else { return nil }
        let end = earlier.startedAt.addingTimeInterval(earlier.duration.seconds)
        let minutes = Int((later.startedAt.timeIntervalSince(end) / 60).rounded(.down))
        guard minutes >= Int(Self.minimum.seconds / 60) else { return nil }
        id = later.id
        let rest = minutes % 60
        label = rest == 0 ? "\(minutes / 60) h quiet" : "\(minutes / 60) h \(rest) m quiet"
    }
}
