struct DayTracker {
    private enum Lead {
        case list, jump, header
    }

    private var visibleRows: Set<HistoryRow.ID> = []
    private var lead = Lead.list

    mutating func headerScrolled() {
        lead = .jump
    }

    mutating func jumpSettled() {
        if lead == .jump { lead = .header }
    }

    mutating func listScrolled(in rows: [HistoryRow]) -> HistoryRow? {
        guard lead == .header else { return nil }
        lead = .list
        return top(in: rows)
    }

    mutating func row(
        _ id: HistoryRow.ID, isVisible: Bool, in rows: [HistoryRow]
    ) -> HistoryRow? {
        if isVisible {
            visibleRows.insert(id)
        } else {
            visibleRows.remove(id)
        }
        return top(in: rows)
    }

    private func top(in rows: [HistoryRow]) -> HistoryRow? {
        guard lead == .list else { return nil }
        return rows.first { visibleRows.contains($0.id) }
    }
}
