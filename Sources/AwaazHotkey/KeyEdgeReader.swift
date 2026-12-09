import AwaazCore
import CoreGraphics
import Foundation

// ADR 0004 D83
/// The push-to-talk key as the tap's thread sees it: raw key events in, edges out.
public struct KeyEdgeReader: Sendable, Equatable {
    /// The key being watched.
    public let hotkey: Hotkey
    /// Whether the key is down right now.
    public private(set) var isHeld = false
    /// How many presses and releases it has made.
    public private(set) var sent = 0
    // ADR 0004 D42
    private var watched = false
    // ADR 0004 D43
    private var read = 0

    static let escapeKeyCode: Int64 = 53

    public init(hotkey: Hotkey) {
        self.hotkey = hotkey
    }

    // ADR 0004 D82
    /// Whether keystrokes count, which is when the take needs the monitor to see them.
    public var watchesKeys: Bool {
        isHeld || watched || read < sent
    }

    /// The app watches keystrokes or not, as of the first `read` presses and releases.
    public mutating func watch(_ watched: Bool, read: Int) {
        self.watched = watched
        self.read = read
    }

    /// The edge an event makes that arrived at time, in seconds on the uptime clock, and was seen at seen, or nil.
    public mutating func edge(
        keyCode: Int64, flags: CGEventFlags, type: CGEventType, at time: TimeInterval,
        seen: ContinuousClock.Instant
    ) -> KeyEdge? {
        switch type {
        case .flagsChanged:
            // ADR 0004 D44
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

    /// The key combo's system hotkey went down or up, or nil when that changes nothing; never for modifier keys alone.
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
