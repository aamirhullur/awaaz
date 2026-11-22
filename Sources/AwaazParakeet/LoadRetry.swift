// ADR 0002 D31
nonisolated struct LoadRetry: Sendable {
    let waits: [Duration]

    static let standard = LoadRetry(waits: [.seconds(10), .seconds(30)])

    // ADR 0002 D32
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
