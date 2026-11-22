struct HistoryChip: Identifiable, Equatable {
    let filter: HistoryFilter
    let count: Int

    var id: HistoryFilter { filter }

    var accessibilityKey: String {
        switch filter {
        case .all: "all"
        case .app(let label): "app." + label
        case .missed: "missed"
        }
    }

    var menuTitle: String {
        filter == .all ? "All apps" : "\(title) (\(count))"
    }

    var title: String {
        switch filter {
        case .all: "All"
        case .app(let label): label
        case .missed: "Did not land"
        }
    }
}
