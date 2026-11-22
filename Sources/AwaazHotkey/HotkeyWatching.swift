// ADR 0013 D313
/// What the take pipeline needs from the push-to-talk key: what it physically did, and when keystrokes are watched.
public protocol HotkeyWatching: Sendable {
    /// True while edges are being delivered.
    var isActive: Bool { get }
    /// Streams the key's edges until `stop`. One consumer at a time.
    func edges() -> AsyncStream<KeyEdge>
    /// Ends delivery and finishes the stream. Safe to call more than once.
    func stop()
    /// Watches keystrokes for Escape while watched, as of the first read edges, or while the key is held or one is unread.
    func watchKeys(_ watched: Bool, read: Int)
}

extension HotkeyMonitor: HotkeyWatching {}
