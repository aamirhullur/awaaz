import Dispatch

// ADR 0012 D65
/// Work that waits on something outside this process, such as another app's Accessibility.
public enum Blocking {
    /// Runs `work` on a Dispatch global queue, never on a thread of the Swift concurrency pool.
    public static func run<Value>(
        qos: DispatchQoS.QoSClass = .userInitiated,
        _ work: @escaping @Sendable () -> sending Value
    ) async -> sending Value {
        await run(on: .global(qos: qos), work)
    }

    /// Runs `work` on `queue`, never on a thread of the Swift concurrency pool.
    public static func run<Value>(
        on queue: DispatchQueue, _ work: @escaping @Sendable () -> sending Value
    ) async -> sending Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Runs throwing `work` on `queue`, never on a thread of the Swift concurrency pool.
    public static func run<Value>(
        on queue: DispatchQueue, _ work: @escaping @Sendable () throws -> sending Value
    ) async throws -> sending Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }
}
