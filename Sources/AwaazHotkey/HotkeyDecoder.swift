import AwaazCore
import CoreGraphics
import Foundation

/// Turns the tapped keyboard events of the watched key into hotkey events, with the lock gesture:
/// a tap is a press released within `tapLimit`, and a press within `lockWindow` of a tap's
/// release locks the take, reported as `.lock` instead of `.down`. While locked the next press
/// is reported as `.up` and its release is swallowed, as is the release of the press that
/// locked. With `toggles` every press that starts a take locks it, so a tap starts and the next
/// press stops. Escape counts while the key is held or a take is locked, and ends the lock.
/// Modifier keys alone are pressed when the last of them goes down and released when the first
/// comes up; an ordinary key pressed while they are held means they were the start of some other
/// shortcut, and the take they started is abandoned. A key combo's press and release come from
/// its system hotkey through `comboKey(isDown:at:)`. Pure: the monitor keeps one decoder and
/// hands it each event with the time it arrived.
public struct HotkeyDecoder: Sendable, Equatable {
    /// The key being watched.
    public let hotkey: Hotkey
    /// Whether a press locks the take on its own, with no hold and no double tap. Changing it
    /// keeps a locked take locked: its next press still ends it.
    public var toggles: Bool
    /// Whether the key is down right now.
    public private(set) var isHeld = false
    /// Whether a take is locked on.
    public private(set) var isLocked = false
    /// When the press that is held now went down, while it may still be a tap.
    private var pressedAt: TimeInterval?
    /// When the last tap was released, while a press may still lock after it.
    private var tapEndedAt: TimeInterval?
    /// Whether the next release belongs to a press that locked or stopped a lock.
    private var swallowsRelease = false
    /// Whether the press held now started a take, which another key would abandon.
    private var startedTake = false

    static let escapeKeyCode: Int64 = 53
    /// The longest press that still counts as a tap, in seconds.
    public static let tapLimit: TimeInterval = 0.3
    /// How soon after a tap's release a press locks, in seconds.
    public static let lockWindow: TimeInterval = 0.4

    public init(hotkey: Hotkey, toggles: Bool = false) {
        self.hotkey = hotkey
        self.toggles = toggles
    }

    /// Whether Escape counts, which is when the monitor needs to see keystrokes at all.
    public var watchesEscape: Bool {
        isHeld || isLocked
    }

    /// Decodes an event that arrived at `time`, in seconds on any steady clock, or nil when it
    /// does not change the take.
    public mutating func decode(
        keyCode: Int64, flags: CGEventFlags, type: CGEventType, at time: TimeInterval
    ) -> HotkeyEvent? {
        switch type {
        case .flagsChanged:
            // Only a change to one of the hotkey's own keys counts, so a flag another key
            // reports on its own never presses it.
            guard case .modifierKeys(let keys) = hotkey,
                let key = Hotkey.ModifierKey(keyCode: keyCode), keys.contains(key)
            else { return nil }
            let allDown = keys.isSubset(of: Hotkey.ModifierKey.down(in: flags.rawValue))
            return toggle(isDown: allDown, at: time)
        case .keyDown:
            if keyCode == Self.escapeKeyCode, watchesEscape {
                // Escape cancels the take, and a locked take's lock with it. The press it
                // cancelled is no tap, so its release cannot lock the next press.
                isLocked = false
                tapEndedAt = nil
                pressedAt = nil
                startedTake = false
                return .escape
            }
            guard isHeld, startedTake, case .modifierKeys = hotkey else { return nil }
            return abandon()
        default:
            return nil
        }
    }

    /// The key combo's system hotkey went down or up at `time`, or nil when that changes
    /// nothing. Modifier keys alone never come this way.
    public mutating func comboKey(isDown: Bool, at time: TimeInterval) -> HotkeyEvent? {
        guard case .keyCombo = hotkey else { return nil }
        return toggle(isDown: isDown, at: time)
    }

    /// Ends a lock the app ended itself, at its time limit or on a failure, so the next press
    /// starts a take again. Does nothing when no take is locked.
    public mutating func unlock() {
        guard isLocked else { return }
        isLocked = false
        tapEndedAt = nil
    }

    private mutating func toggle(isDown: Bool, at time: TimeInterval) -> HotkeyEvent? {
        switch (isDown, isHeld) {
        case (true, false): press(at: time)
        case (false, true): release(at: time)
        default: nil
        }
    }

    private mutating func press(at time: TimeInterval) -> HotkeyEvent {
        isHeld = true
        pressedAt = nil
        if isLocked {
            isLocked = false
            swallowsRelease = true
            startedTake = false
            return .up
        }
        startedTake = true
        if toggles || tapEndedAt.map({ time - $0 <= Self.lockWindow }) == true {
            tapEndedAt = nil
            isLocked = true
            swallowsRelease = true
            return .lock
        }
        tapEndedAt = nil
        pressedAt = time
        return .down
    }

    /// Another key went down while the hotkey's modifiers were held: they were part of some
    /// other shortcut, so the take they started goes, its lock with it, and their release is
    /// swallowed.
    private mutating func abandon() -> HotkeyEvent {
        isLocked = false
        tapEndedAt = nil
        pressedAt = nil
        startedTake = false
        swallowsRelease = true
        return .abandon
    }

    private mutating func release(at time: TimeInterval) -> HotkeyEvent? {
        isHeld = false
        startedTake = false
        defer { pressedAt = nil }
        if swallowsRelease {
            swallowsRelease = false
            return nil
        }
        if let pressedAt, time - pressedAt <= Self.tapLimit {
            tapEndedAt = time
        } else {
            tapEndedAt = nil
        }
        return .up
    }
}
