import AwaazCore
import CoreGraphics
import Foundation

/// The push-to-talk key as the tap's thread sees it: raw key events in, edges out. It knows only
/// whether the key is held and whether the app watches keystrokes, never the lock gesture, which
/// the app decodes from the edges. Modifier keys alone are pressed when the last of them goes
/// down and released when the first comes up. A key combo's press and release come from its
/// system hotkey through `comboKey(isDown:at:seen:)`. Pure: the monitor keeps one reader and
/// hands it each event with the times it arrived.
public struct KeyEdgeReader: Sendable, Equatable {
    /// The key being watched.
    public let hotkey: Hotkey
    /// Whether the key is down right now.
    public private(set) var isHeld = false
    /// How many presses and releases it has made.
    public private(set) var sent = 0
    /// Whether the app wants keystrokes with the key up, as a locked take's Escape does.
    private var watched = false
    /// How many presses and releases the app had read when it last said whether it watches.
    private var read = 0

    static let escapeKeyCode: Int64 = 53

    public init(hotkey: Hotkey) {
        self.hotkey = hotkey
    }

    /// Whether keystrokes count, which is when the monitor needs to see them at all: also
    /// while the app has yet to read a press or release, which may have locked a take whose
    /// Escape it will want.
    public var watchesKeys: Bool {
        isHeld || watched || read < sent
    }

    /// The app watches keystrokes or not, as of the first `read` presses and releases.
    public mutating func watch(_ watched: Bool, read: Int) {
        self.watched = watched
        self.read = read
    }

    /// The edge an event makes that arrived at `time`, in seconds on the uptime clock, and was
    /// seen at `seen`, or nil when it makes none.
    public mutating func edge(
        keyCode: Int64, flags: CGEventFlags, type: CGEventType, at time: TimeInterval,
        seen: ContinuousClock.Instant
    ) -> KeyEdge? {
        switch type {
        case .flagsChanged:
            // Only a change to one of the hotkey's own keys counts, so a flag another key
            // reports on its own never presses it.
            guard case .modifierKeys(let keys) = hotkey,
                let key = Hotkey.ModifierKey(keyCode: keyCode), keys.contains(key)
            else { return nil }
            let allDown = keys.isSubset(of: Hotkey.ModifierKey.down(in: flags.rawValue))
            return toggle(isDown: allDown, at: time, seen: seen)
        case .keyDown:
            guard watchesKeys else { return nil }
            if keyCode == Self.escapeKeyCode { return .escape }
            guard isHeld, case .modifierKeys = hotkey else { return nil }
            return .otherKey
        default:
            return nil
        }
    }

    /// The key combo's system hotkey went down or up, or nil when that changes nothing. Modifier
    /// keys alone never come this way.
    public mutating func comboKey(
        isDown: Bool, at time: TimeInterval, seen: ContinuousClock.Instant
    ) -> KeyEdge? {
        guard case .keyCombo = hotkey else { return nil }
        return toggle(isDown: isDown, at: time, seen: seen)
    }

    private mutating func toggle(
        isDown: Bool, at time: TimeInterval, seen: ContinuousClock.Instant
    ) -> KeyEdge? {
        guard isDown != isHeld else { return nil }
        isHeld = isDown
        sent += 1
        return isDown ? .down(at: time, seen: seen) : .up(at: time, seen: seen)
    }
}
