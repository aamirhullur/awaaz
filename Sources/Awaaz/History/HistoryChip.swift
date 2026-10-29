/// One choice in the Takes header's filter: All, an app used on the shown day, or the shown
/// day's takes that did not land, with its take count.
struct HistoryChip: Identifiable, Equatable {
    let filter: HistoryFilter
    let count: Int

    var id: HistoryFilter { filter }

    /// The chip's part of its accessibility identifier: all, missed, or app.<name>.
    var accessibilityKey: String {
        switch filter {
        case .all: "all"
        case .app(let label): "app." + label
        case .missed: "missed"
        }
    }

    /// The choice in the header's filter menu: All apps, or the title with its count.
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
