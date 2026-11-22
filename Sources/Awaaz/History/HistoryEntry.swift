import Foundation

enum HistoryEntry: Identifiable, Equatable {
    case take(HistoryRow)
    case quiet(HistoryQuietGap)

    var id: String {
        switch self {
        case .take(let row): row.id.uuidString
        case .quiet(let gap): "quiet." + gap.id.uuidString
        }
    }

    var row: HistoryRow? {
        if case .take(let row) = self { row } else { nil }
    }
}

extension HistorySection {
    // ADR 0011 D132
    func entries(showingQuiet: Bool, calendar: Calendar = .current) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        for (index, row) in rows.enumerated() {
            entries.append(.take(row))
            guard showingQuiet, index + 1 < rows.count,
                let gap = HistoryQuietGap(from: rows[index + 1], to: row, calendar: calendar)
            else { continue }
            entries.append(.quiet(gap))
        }
        return entries
    }
}
