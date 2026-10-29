import Foundation

/// Where the History list should scroll next, asked for by the header's arrows or a take being shown.
enum HistoryScrollRequest: Equatable {
    /// A day's header.
    case day(Date)
    /// One take's row.
    case take(UUID)
}
