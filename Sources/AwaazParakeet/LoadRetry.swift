/// How a model load that failed is tried again. CoreML can fail to build the encoder's plan
/// while the Mac is busy: both apps restarted on a wake from hibernate, at a load average of 55,
/// failed to load, and the same load took 14 s at the next press (2026-11-06). Without a retry
/// the models stayed unloaded until that press, which was refused while they loaded.
nonisolated struct LoadRetry: Sendable {
    /// The waits before each attempt after the first.
    let waits: [Duration]

    /// Two more attempts, 10 s and then 30 s after the one before failed.
    static let standard = LoadRetry(waits: [.seconds(10), .seconds(30)])

    /// Runs `load` until it succeeds or the waits run out, sleeping on `clock` between attempts,
    /// and throws the last failure; `failed` hears each failure that is tried again. A
    /// cancelled load is not tried again.
    func run<T, C: Clock<Duration>>(
        on clock: C, failed: (any Error, _ attempt: Int) -> Void = { _, _ in },
        _ load: () async throws -> T
    ) async throws -> T {
        for (attempt, wait) in waits.enumerated() {
            do {
                return try await load()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failed(error, attempt + 1)
            }
            try await clock.sleep(for: wait)
        }
        return try await load()
    }
}
