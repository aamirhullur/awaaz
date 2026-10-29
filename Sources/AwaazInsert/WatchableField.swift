import Darwin

/// Why a read of a watched field failed.
enum FieldReadError: Error, Sendable, Equatable {
    /// The element is gone: destroyed, or its app quit.
    case invalid
    /// The app did not answer in time or refused; the next read may work.
    case failed
}

/// One text element held from paste time, as the field watcher reads it. Offsets are UTF-16
/// units. The real one wraps an AXUIElement with the 0.2 s messaging timeout; tests use a fake.
/// Used only on the watcher's thread.
protocol WatchableField: AnyObject {
    /// The process that owns the element.
    var pid: pid_t { get }
    /// Whether `other` is this same element.
    func isSame(as other: any WatchableField) -> Bool
    /// The length of the element's text.
    func characterCount() throws(FieldReadError) -> Int
    /// The text in `range`, which lies within the element's text.
    func string(in range: Range<Int>) throws(FieldReadError) -> String
    /// The element's whole text, read once, for the read-back.
    func value() throws(FieldReadError) -> String
    /// The selected range, or the caret as an empty range; nil when the element does not say.
    func selection() -> Range<Int>?
    /// Whether the element is a password field now; a field can turn into one.
    func isSecure() -> Bool
    /// Whether an input method is composing text in the element, where the app reports it.
    func isComposing() -> Bool
    /// Whether the element has keyboard focus in its app.
    func isFocused() -> Bool
    /// The web class names on the element and its nearest ancestors, which give away terminals
    /// and code editors inside Electron and browser apps; empty for native elements.
    func classNames() -> [String]
}

/// What the system reports about watched elements and their apps.
enum FieldEvent {
    case valueChanged(any WatchableField)
    case selectionChanged(any WatchableField)
    case destroyed(any WatchableField)
    case focusChanged(pid_t)
    case appActivated(pid_t)
    case appDeactivated(pid_t)
}

/// The Accessibility surface beyond one element: the focus, and notifications. The real one is
/// `AccessibilityWatchSystem`; tests use a fake. Used only on the watcher's thread.
protocol FieldWatchSystem: AnyObject {
    /// The element with keyboard focus right now.
    func focusedField() -> (any WatchableField)?
    /// The process of the app that has keyboard focus.
    func frontmostPID() -> pid_t?
    /// Starts delivering the element's and its app's notifications to `handler`; false when the
    /// app refused them, and the watch polls instead. Calls nest: each needs an `unobserve`.
    func observe(_ field: any WatchableField) -> Bool
    /// Stops what the matching `observe` started.
    func unobserve(_ field: any WatchableField)
    /// Where notifications go.
    var handler: ((FieldEvent) -> Void)? { get set }
}

/// The clock and input history the watcher judges by. The real one reads the uptime clock and
/// CGEventSource; tests use a fake.
protocol InputClock: AnyObject, Sendable {
    /// Seconds on a monotonic clock.
    var now: Double { get }
    /// Seconds since the last key down or mouse down in the session, whichever was later.
    func secondsSinceInput() -> Double
    /// How many key downs the session has seen, a counter that only moves forward.
    func keyDownCount() -> UInt32
}
