import Foundation

// ADR 0004 D81
/// What the push-to-talk key physically did, as the tap's thread saw it.
public enum KeyEdge: Sendable, Equatable {
    // ADR 0004 D80
    /// The hotkey went down at time, in seconds on the uptime clock; the tap saw it at seen.
    case down(at: TimeInterval, seen: ContinuousClock.Instant)
    /// The hotkey came up, timed as `down` is.
    case up(at: TimeInterval, seen: ContinuousClock.Instant)
    /// Escape went down while keystrokes were watched.
    case escape
    /// Another key went down while the hotkey's modifier keys were held.
    case otherKey

    /// When the tap saw the hotkey go down or up; nil for a keystroke.
    public var seen: ContinuousClock.Instant? {
        switch self {
        case .down(_, let seen), .up(_, let seen): seen
        case .escape, .otherKey: nil
        }
    }
}
