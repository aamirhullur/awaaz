import Foundation

/// What the push-to-talk key physically did, as the tap's thread saw it. The lock gesture is
/// decoded from these on the main actor, beside the takes it locks. Which ordinary key went
/// down never crosses.
public enum KeyEdge: Sendable, Equatable {
    /// The hotkey went down at `time`, in seconds on the uptime clock, which the tap and lock
    /// windows measure; the tap saw it at `seen`, for the take's timings.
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
