struct DayTracker {
    private var visibleRows: Set<HistoryRow.ID> = []
    private var listLeads = true

    mutating func headerScrolled() {
        listLeads = false
    }

    mutating func personScrolled(in rows: [HistoryRow]) -> HistoryRow? {
        listLeads = true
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
        guard listLeads else { return nil }
        return rows.first { visibleRows.contains($0.id) }
    }
}
