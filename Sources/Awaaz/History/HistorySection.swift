import Foundation

struct HistorySection: Identifiable, Equatable {
    // ADR 0011 D153
    let day: Date
    let title: String
    let rows: [HistoryRow]

    var id: Date { day }

    nonisolated static func title(for day: Date, today: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: today) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
            calendar.isDate(day, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
