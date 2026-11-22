enum HistoryFilter: Hashable {
    case all
    case app(String)
    case missed

    func admits(_ row: HistoryRow) -> Bool {
        switch self {
        case .all: true
        case .app(let label): row.appLabel == label
        case .missed: row.didNotLand
        }
    }
}
