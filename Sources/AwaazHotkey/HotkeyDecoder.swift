import Foundation

/// Turns the push-to-talk key's edges into hotkey events, with the lock gesture: a tap is a press
/// released within `tapLimit`, and a press within `lockWindow` of a tap's release locks the take,
/// reported as `.lock` instead of `.down`. While locked the next press is reported as `.up` and
/// its release is swallowed, as is the release of the press that locked. With `toggles` every
/// press that starts a take locks it, so a tap starts and the next press stops. Escape counts
/// while the key is held or a take is locked, and ends the lock. Another key while the hotkey's
/// modifier keys are held means they were the start of some other shortcut, and the take they
/// started is abandoned. Pure: the app keeps one decoder on the main actor, beside the takes it
/// locks, and hands it each edge from the tap.
public struct HotkeyDecoder: Sendable, Equatable {
    /// Whether a press locks the take on its own, with no hold and no double tap. Changing it
    /// keeps a locked take locked: its next press still ends it.
    public var toggles: Bool
    /// Where the gesture is. Each case holds only what is true in it, so a tap's release time
    /// cannot outlive the tap's window into a lock, nor a press's time outlive its press.
    private enum State: Sendable, Equatable {
        /// The key is up and nothing is pending.
        case idle
        /// The key is up after a tap released at this time; a press within `lockWindow` locks.
        case tapped(releasedAt: TimeInterval)
        /// The key is up and a take is locked on.
        case locked
        /// The key is held for a take that started at this time, which may still be a tap.
        case holding(pressedAt: TimeInterval)
        /// The key is held and its take was cancelled with Escape: no tap, but its release is
        /// still the take's `.up`.
        case escaped
        /// The key is held on the press that locked the take; its release is swallowed.
        case locking
        /// The key is held on the press that locked, but the app ended that lock; its release is
        /// swallowed and another key still abandons.
        case lockEnded
        /// The key is held on a press whose take is over, by stopping a lock, by Escape on a
        /// locking press, or by being abandoned; its release is swallowed.
        case spent
    }

    private var state = State.idle

    /// Whether the key is down right now.
    public var isHeld: Bool {
        switch state {
        case .idle, .tapped, .locked: false
        case .holding, .escaped, .locking, .lockEnded, .spent: true
        }
    }

    /// Whether a take is locked on.
    public var isLocked: Bool {
        switch state {
        case .locked, .locking: true
        default: false
        }
    }

    /// Whether the press held now started a take, which another key would abandon.
    private var startedTake: Bool {
        switch state {
        case .holding, .locking, .lockEnded: true
        default: false
        }
    }

    /// The longest press that still counts as a tap, in seconds.
    public static let tapLimit: TimeInterval = 0.3
    /// How soon after a tap's release a press locks, in seconds.
    public static let lockWindow: TimeInterval = 0.4

    public init(toggles: Bool = false) {
        self.toggles = toggles
    }

    /// Whether Escape counts, which is when the tap needs to see keystrokes at all.
    public var watchesEscape: Bool {
        isHeld || isLocked
    }

    /// Decodes an edge, or nil when it does not change the take.
    public mutating func decode(_ edge: KeyEdge) -> HotkeyEvent? {
        switch edge {
        case .down(let time, _):
            return toggle(isDown: true, at: time)
        case .up(let time, _):
            return toggle(isDown: false, at: time)
        case .escape:
            guard watchesEscape else { return nil }
            // Escape cancels the take, and a locked take's lock with it. The press it cancelled
            // is no tap, so its release cannot lock the next press.
            state =
                switch state {
                case .holding, .escaped: .escaped
                case .locking, .lockEnded, .spent: .spent
                case .idle, .tapped, .locked: .idle
                }
            return .escape
        case .otherKey:
            guard startedTake else { return nil }
            return abandon()
        }
    }

    /// Ends a lock the app ended itself, at its time limit or on a failure, so the next press
    /// starts a take again. Does nothing when no take is locked.
    public mutating func unlock() {
        switch state {
        case .locked: state = .idle
        case .locking: state = .lockEnded
        default: break
        }
    }

    /// The tap that saw the key go down stopped, so its release never comes: a take the press
    /// holds ends as on a release that is no tap, and a lock it made is kept. Returns what the
    /// take should hear.
    public mutating func forgetPress() -> HotkeyEvent? {
        switch state {
        case .holding, .escaped:
            state = .idle
            return .up
        case .locking:
            state = .locked
            return nil
        case .lockEnded, .spent:
            state = .idle
            return nil
        case .idle, .tapped, .locked:
            return nil
        }
    }

    private mutating func toggle(isDown: Bool, at time: TimeInterval) -> HotkeyEvent? {
        switch (isDown, isHeld) {
        case (true, false): press(at: time)
        case (false, true): release(at: time)
        default: nil
        }
    }

    private mutating func press(at time: TimeInterval) -> HotkeyEvent {
        if case .locked = state {
            state = .spent
            return .up
        }
        if case .tapped(let releasedAt) = state, time - releasedAt <= Self.lockWindow {
            state = .locking
            return .lock
        }
        if toggles {
            state = .locking
            return .lock
        }
        state = .holding(pressedAt: time)
        return .down
    }

    /// Another key went down while the hotkey's modifiers were held: they were part of some
    /// other shortcut, so the take they started goes, its lock with it, and their release is
    /// swallowed.
    private mutating func abandon() -> HotkeyEvent {
        state = .spent
        return .abandon
    }

    private mutating func release(at time: TimeInterval) -> HotkeyEvent? {
        switch state {
        case .locking:
            state = .locked
            return nil
        case .lockEnded, .spent:
            state = .idle
            return nil
        case .holding(let pressedAt) where time - pressedAt <= Self.tapLimit:
            state = .tapped(releasedAt: time)
            return .up
        case .holding, .escaped:
            state = .idle
            return .up
        case .idle, .tapped, .locked:
            return nil
        }
    }
}
