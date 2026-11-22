import Darwin

// ADR 0005 D242
/// Told just before Awaaz itself writes into a field.
public protocol OwnWriteObserving: Sendable {
    /// Awaaz is about to write into the focused element of process pid; nil when the process is not known.
    func awaazWillWrite(pid: pid_t?)
}
