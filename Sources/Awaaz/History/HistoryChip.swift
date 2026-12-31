struct HistoryChip: Equatable {
    let filter: HistoryFilter
    let count: Int

    var accessibilityKey: String {
        switch filter {
        case .all: "all"
        case .app(let label): "app." + label
        case .missed: "missed"
        }
    }

    var menuTitle: String {
        switch filter {
        case .all: "All apps"
        case .app(let label): "\(label) (\(count))"
        case .missed: "Did not land (\(count))"
        }
    }
}
