import Darwin

/// Told just before Awaaz itself writes into a field, so a watch on that field does not take the
/// write for the person's own edit: the paster calls it before each Cmd+V, the undoer before it
/// deletes. The field watcher is the real one.
public protocol OwnWriteObserving: Sendable {
    /// Awaaz is about to write into the focused element of process `pid`; nil when the process
    /// is not known.
    func awaazWillWrite(pid: pid_t?)
}
