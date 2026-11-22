import Foundation

struct HistorySection: Identifiable, Equatable {
    // ADR 0011 D153
    let day: Date
    let title: String
    let rows: [HistoryRow]

    var id: Date { day }
}
