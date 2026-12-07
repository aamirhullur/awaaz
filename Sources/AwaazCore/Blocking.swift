import Dispatch

// ADR 0012 D65
/// Work that waits on something outside this process, such as another app's Accessibility.
public enum Blocking {
    /// Runs `work` on a Dispatch thread, never on a thread of the Swift concurrency pool.
    public static func run<Value>(
        qos: DispatchQoS.QoSClass = .userInitiated,
        _ work: @escaping @Sendable () -> sending Value
    ) async -> sending Value {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: qos).async { continuation.resume(returning: work()) }
        }
    }
}
