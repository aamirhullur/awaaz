import Foundation

/// What the helper does about an ending.
enum Verdict: Equatable, Sendable {
    /// It ended on purpose; the app stays closed.
    case leave
    /// It crashed; the app opens again.
    case relaunch
    /// It crashed with `RelaunchPolicy.limit` relaunches already inside the window: a crash
    /// loop, so the app stays closed and the fault is logged.
    case giveUp
}

/// The decision, pure. A crash relaunches the app; an ending on purpose never does; and the
/// crash loop guard allows at most `limit` relaunches inside `window`, so an app that crashes at
/// every launch opens three times, not forever.
enum RelaunchPolicy {
    static let limit = 3
    static let window: TimeInterval = 120

    /// The verdict for `ending` at `now`, given the times of earlier relaunches.
    static func verdict(for ending: Ending, after relaunches: [Date], at now: Date) -> Verdict {
        guard !ending.isIntentional else { return .leave }
        return recent(relaunches, at: now).count < limit ? .relaunch : .giveUp
    }

    /// The relaunches inside the window before `now`. Older ones drop out, and so do any after
    /// it, which only a clock set back can leave.
    static func recent(_ relaunches: [Date], at now: Date) -> [Date] {
        relaunches.filter { $0 <= now && now.timeIntervalSince($0) < window }
    }
}
