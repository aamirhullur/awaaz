import Foundation

enum HistoryScrollRequest: Equatable {
    case day(Date)
    case take(UUID)
}
