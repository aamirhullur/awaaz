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
    // ADR 0004 D26
    private enum State: Sendable, Equatable {
        case idle
        // ADR 0004 D27
        case tapped(releasedAt: TimeInterval)
        case locked
        // ADR 0004 D28
        case holding(pressedAt: TimeInterval)
        // ADR 0004 D29
        case escaped
        // ADR 0004 D30
        case locking
        // ADR 0004 D31
        case lockEnded
        // ADR 0004 D32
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

    // ADR 0004 D33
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
            // ADR 0004 D34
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

    // ADR 0004 D35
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
