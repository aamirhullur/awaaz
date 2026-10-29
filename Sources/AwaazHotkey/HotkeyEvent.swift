/// What the push-to-talk key did.
public enum HotkeyEvent: Sendable, Equatable {
    /// Pressed: a take starts, or stops when it was locked.
    case down
    /// Released: the take ends. A press that stops a locked take also reports this.
    case up
    /// Pressed again right after a tap: the take records hands-free until the next press.
    case lock
    /// Escape while the key is held or a take is locked.
    case escape
    /// Another key while the hotkey's modifier keys were held, as for Command C with Command
    /// as the hotkey: the take those modifiers started is cancelled.
    case abandon
}
