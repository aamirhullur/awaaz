import Darwin

enum FieldReadError: Error, Sendable, Equatable {
    // ADR 0005 D146
    case invalid
    // ADR 0005 D147
    case failed
    // ADR 0005 D256
    case moved
}

// ADR 0005 D148
protocol WatchableField: AnyObject {
    var pid: pid_t { get }
    func isSame(as other: any WatchableField) -> Bool
    func characterCount() throws(FieldReadError) -> Int
    func string(in range: Range<Int>) throws(FieldReadError) -> String
    func value() throws(FieldReadError) -> String
    // ADR 0005 D149
    func selection() -> Range<Int>?
    // ADR 0005 D150
    func isSecure() -> Bool
    // ADR 0005 D151
    func isComposing() -> Bool
    func isFocused() -> Bool
    // ADR 0005 D152
    func classNames() -> [String]
}

enum FieldEvent {
    case valueChanged(any WatchableField)
    case selectionChanged(any WatchableField)
    case destroyed(any WatchableField)
    case focusChanged(pid_t)
    case appActivated(pid_t)
    case appDeactivated(pid_t)
}

// ADR 0005 D153
protocol FieldWatchSystem: AnyObject {
    func focusedField() -> (any WatchableField)?
    func frontmostPID() -> pid_t?
    // ADR 0005 D154
    func observe(_ field: any WatchableField)
    func unobserve(_ field: any WatchableField)
    var handler: ((FieldEvent) -> Void)? { get set }
}

// ADR 0005 D155
protocol InputClock: AnyObject, Sendable {
    // ADR 0005 D156
    var now: Double { get }
    // ADR 0005 D157
    func lastInput() -> Double
    // ADR 0005 D158
    func keyDownCount() -> UInt32
    func watchKeys(_ watched: Bool)
}
