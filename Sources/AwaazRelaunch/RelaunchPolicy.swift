import Foundation

enum Verdict: Equatable, Sendable {
    case leave
    case relaunch
    // ADR 0010 D79
    case giveUp
}

// ADR 0012 D35
enum RelaunchPolicy {
    static let limit = 3
    static let window: TimeInterval = 120

    static func verdict(for ending: Ending, after relaunches: [Date], at now: Date) -> Verdict {
        guard !ending.isIntentional else { return .leave }
        return recent(relaunches, at: now).count < limit ? .relaunch : .giveUp
    }

    // ADR 0010 D80
    static func recent(_ relaunches: [Date], at now: Date) -> [Date] {
        relaunches.filter { $0 <= now && now.timeIntervalSince($0) < window }
    }
}
