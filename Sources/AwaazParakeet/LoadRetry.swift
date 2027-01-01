import os

// ADR 0002 D31
nonisolated struct LoadRetry: Sendable {
    let waits: [Duration]

    static let standard = LoadRetry(waits: [.seconds(10), .seconds(30)])

    // ADR 0002 D32
    func run<T, C: Clock<Duration>>(
        on clock: C, _ load: () async throws -> T
    ) async throws -> T {
        for (attempt, wait) in waits.enumerated() {
            do {
                return try await load()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                Log.parakeet.error(
                    "unified models failed to load, attempt \(attempt + 1), trying again: \(error)")
            }
            try await clock.sleep(for: wait)
        }
        return try await load()
    }
}
