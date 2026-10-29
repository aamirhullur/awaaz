import Foundation

/// One line of a day in the journal: a take, or the quiet before it.
enum HistoryEntry: Identifiable, Equatable {
    case take(HistoryRow)
    case quiet(HistoryQuietGap)

    var id: String {
        switch self {
        case .take(let row): row.id.uuidString
        case .quiet(let gap): "quiet." + gap.id.uuidString
        }
    }

    /// The take, when the entry is one.
    var row: HistoryRow? {
        if case .take(let row) = self { row } else { nil }
    }
}

extension HistorySection {
    /// The day's takes, newest first, with a quiet rule between two an hour or more apart when
    /// `showingQuiet`; a filtered or searched list leaves the rules out, since its takes are no
    /// longer neighbours.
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
