import Foundation

/// One day in the History list: its header and its takes, or an empty day being looked at.
struct HistorySection: Identifiable, Equatable {
    /// The day's midnight, which is also the header's scroll id.
    let day: Date
    let title: String
    let rows: [HistoryRow]

    var id: Date { day }
}
