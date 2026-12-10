import AwaazStore
import Foundation

// ADR 0011 D386
nonisolated struct SavedMeeting: Equatable, Sendable {
    let id: UUID
    let duration: TimeInterval
    let marks: Int
    // ADR 0017 D53
    var ending: MeetingRecord.Ending? = nil

    var summary: String {
        let length =
            switch minutes {
            case 0: "Under a minute"
            case ..<60: "\(minutes) min"
            case let all where all % 60 == 0: "\(all / 60) h"
            case let all: "\(all / 60) h \(all % 60) min"
            }
        return marks > 0 ? "\(length), \(marks) marked" : length
    }

    // ADR 0017 D53
    var reason: String? {
        switch ending {
        case .quiet: "Stopped after 15 min with no speech"
        case nil: nil
        }
    }

    var announcement: String {
        var parts = ["Meeting saved", spokenLength]
        if marks > 0 { parts.append("\(marks) marked") }
        let why = ending == .quiet ? " It stopped after 15 minutes with no speech." : ""
        return parts.joined(separator: ", ") + "." + why + " It is first on the Meetings page."
    }

    private var minutes: Int { Int(max(duration, 0) / 60) }

    private var spokenLength: String {
        func count(_ value: Int, _ unit: String) -> String {
            value == 1 ? "1 \(unit)" : "\(value) \(unit)s"
        }
        let hours = minutes / 60
        let rest = minutes % 60
        return switch (hours, rest) {
        case (0, 0): "under a minute"
        case (0, _): count(rest, "minute")
        case (_, 0): count(hours, "hour")
        default: "\(count(hours, "hour")) \(count(rest, "minute"))"
        }
    }
}
