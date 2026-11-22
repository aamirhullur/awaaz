import Foundation

// ADR 0007 D80
/// Keep takes for: how long a take and its audio stay in history before the app deletes them.
public enum TakeRetention: String, Sendable, Equatable, Codable, CaseIterable {
    case forever
    case thirtyDays
    case sevenDays
    case oneDay
    // ADR 0007 D79
    /// Only the take this launch stored last stays, until the next one is stored or the app quits; every other take is deleted.
    case dontKeep

    /// How long a take stays: nil for ever, zero for not at all.
    public var window: TimeInterval? {
        switch self {
        case .forever: nil
        case .thirtyDays: 30 * Self.day
        case .sevenDays: 7 * Self.day
        case .oneDay: Self.day
        case .dontKeep: 0
        }
    }

    /// The moment takes that started before it are past keeping at `now`; nil when every take is kept.
    public func cutoff(now: Date) -> Date? {
        window.map { now.addingTimeInterval(-$0) }
    }

    /// Whether this keeps takes for less time than `other`, so switching to it deletes some.
    public func isShorter(than other: TakeRetention) -> Bool {
        (window ?? .infinity) < (other.window ?? .infinity)
    }

    // ADR 0007 D78
    /// The choice nearest to the days an older build stored, rounded up so a switch never deletes more than that build would have.
    public init(legacyDays days: Int) {
        switch days {
        case ...0: self = .forever
        case 1: self = .oneDay
        case 2...7: self = .sevenDays
        case 8...30: self = .thirtyDays
        default: self = .forever
        }
    }

    private static let day: TimeInterval = 86_400
}
