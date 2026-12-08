// ADR 0017 D42
/// Waits for whichever comes first: `work`'s answer, or `limit` on `clock`.
public enum Deadline {
    /// `work`'s answer, or nil once `limit` has passed; `work` is cancelled but never awaited, so one that ignores cancellation cannot hold the caller.
    public static func first<Value: Sendable>(
        of work: @escaping @Sendable () async -> Value, within limit: Duration,
        on clock: any Clock<Duration>
    ) async -> Value? {
        let (answers, answer) = AsyncStream<Value?>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let working = Task { answer.yield(await work()) }
        let timing = Task {
            try? await clock.sleep(for: limit)
            answer.yield(nil)
        }
        defer {
            working.cancel()
            timing.cancel()
            answer.finish()
        }
        for await first in answers {
            return first
        }
        return nil
    }
}
