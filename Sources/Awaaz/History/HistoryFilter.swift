/// The chip in force on the Takes page: every take, one app's, or the ones that did not land.
enum HistoryFilter: Hashable {
    case all
    /// Takes whose app label is this one.
    case app(String)
    /// Takes that did not land, by `MissedTake`.
    case missed

    /// Whether `row` passes the filter.
    func admits(_ row: HistoryRow) -> Bool {
        switch self {
        case .all: true
        case .app(let label): row.appLabel == label
        case .missed: row.didNotLand
        }
    }
}
