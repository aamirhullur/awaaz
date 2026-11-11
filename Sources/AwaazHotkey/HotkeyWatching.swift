/// What the take pipeline needs from the push-to-talk key: its events, and a way to end a lock
/// the app ended itself. `HotkeyMonitor` is the real one; tests drive a real `HotkeyDecoder`
/// through a scripted one, so the decoder and the app are tested together.
public protocol HotkeyWatching: Sendable {
    /// True while events are being delivered.
    var isActive: Bool { get }
    /// Streams the key's events until `stop`. One consumer at a time.
    func events() -> AsyncStream<HotkeyEvent>
    /// Ends delivery and finishes the stream. Safe to call more than once.
    func stop()
    /// Switches tap to toggle on or off from the next press.
    func setToggles(_ toggles: Bool)
    /// Ends a locked take's lock from the app's side.
    func unlock()
    /// When the key event behind the last `event` was seen, if it was.
    func time(of event: HotkeyEvent) -> ContinuousClock.Instant?
}

extension HotkeyMonitor: HotkeyWatching {}
