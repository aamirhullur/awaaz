import Foundation

/// The quiet between two takes of one day, drawn as a rule in the journal when it lasted an
/// hour or more: `6 h 35 m quiet`.
struct HistoryQuietGap: Identifiable, Equatable {
    /// The take the quiet ended with, the newer of the two, which names the rule.
    let id: HistoryRow.ID
    let label: String

    /// The shortest quiet that gets a rule.
    static let minimum: Duration = .seconds(3600)

    /// The quiet from the end of `earlier` to the start of `later`, or nil when it is under an
    /// hour or the two are on different days.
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
