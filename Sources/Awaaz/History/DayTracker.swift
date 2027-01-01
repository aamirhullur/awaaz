// ADR 0011 D166
final class DayTracker {
    private var visibleRows: Set<HistoryRow.ID> = []
    private var headerLeads = false

    func headerScrolled() {
        headerLeads = true
    }

    func listScrolled(in rows: [HistoryRow]) -> HistoryRow? {
        guard headerLeads else { return nil }
        headerLeads = false
        return top(in: rows)
    }

    func row(_ id: HistoryRow.ID, isVisible: Bool, in rows: [HistoryRow]) -> HistoryRow? {
        if isVisible {
            visibleRows.insert(id)
        } else {
            visibleRows.remove(id)
        }
        return top(in: rows)
    }

    private func top(in rows: [HistoryRow]) -> HistoryRow? {
        headerLeads ? nil : rows.first { visibleRows.contains($0.id) }
    }
}
