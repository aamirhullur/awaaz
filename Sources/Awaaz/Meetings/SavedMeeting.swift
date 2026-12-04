import Foundation

// ADR 0011 D386
nonisolated struct SavedMeeting: Equatable, Sendable {
    let id: UUID
    let duration: TimeInterval
    let screens: Int
    let marks: Int

    var summary: String {
        var parts = [Self.length(duration)]
        if screens > 0 { parts.append(screens == 1 ? "1 screen" : "\(screens) screens") }
        if marks > 0 { parts.append("\(marks) marked") }
        return parts.joined(separator: ", ")
    }

    private static func length(_ duration: TimeInterval) -> String {
        let minutes = Int((max(duration, 0) / 60).rounded())
        guard minutes > 0 else { return "Under a minute" }
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
