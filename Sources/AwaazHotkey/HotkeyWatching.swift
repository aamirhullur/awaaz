/// What the take pipeline needs from the push-to-talk key: what it physically did, and a say in
/// when ordinary keystrokes are watched. `HotkeyMonitor` is the real one; tests post keys through
/// a scripted one, so the app's decoder and its takes are tested together.
public protocol HotkeyWatching: Sendable {
    /// True while edges are being delivered.
    var isActive: Bool { get }
    /// Streams the key's edges until `stop`. One consumer at a time.
    func edges() -> AsyncStream<KeyEdge>
    /// Ends delivery and finishes the stream. Safe to call more than once.
    func stop()
    /// Watches ordinary keystrokes for Escape while `watched`, as of the first `read` presses
    /// and releases since `edges()`, as well as while the key is held or a later one is unread.
    func watchKeys(_ watched: Bool, read: Int)
}

extension HotkeyMonitor: HotkeyWatching {}
