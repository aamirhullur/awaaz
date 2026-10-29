import Synchronization

/// A clock that moves only when a test moves it, for the coordinator's deadlines, the pill's
/// holds and the microphone's release tail: a sleep on it waits until `advance` or `run`
/// reaches its deadline, so a test never waits on real time for a hold to pass, and a deadline
/// never fires because a loaded machine (or a sanitizer) ran the real work slowly. Written here rather than taken from
/// swift-clocks: its TestClock finds new sleepers by yielding a fixed number of times, where
/// `run` here waits for a due sleeper on real time, which holds up under a 15 times slower
/// sanitizer run, and it brings two more packages for one small type.
public nonisolated final class TestClock: Clock, Sendable {
    public init() {}

    public struct Instant: InstantProtocol {
        /// The time since the clock was made.
        public let offset: Duration

        public func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        public func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        public static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let id: Int
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [Sleeper] = []
        var nextID = 0
    }

    private let state = Mutex(State())

    public var now: Instant { state.withLock { $0.now } }

    public var minimumResolution: Duration { .zero }

    /// How many sleeps are waiting on the clock.
    public var sleeping: Int { state.withLock { $0.sleepers.count } }

    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, any Error>) in
                register(id: id, deadline: deadline, continuation: continuation)
            }
        } onCancel: {
            cancel(id: id)
        }
    }

    /// Keeps a sleep until its deadline, or ends it now when it is already due or cancelled.
    private func register(
        id: Int, deadline: Instant, continuation: CheckedContinuation<Void, any Error>
    ) {
        // A cancel that came first found no sleeper to end, and it sets the flag before it runs.
        let cancelled = Task.isCancelled
        let due = state.withLock { state -> Bool in
            guard !cancelled, state.now < deadline else { return true }
            state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
            return false
        }
        guard due else { return }
        if cancelled {
            continuation.resume(throwing: CancellationError())
        } else {
            continuation.resume()
        }
    }

    /// Ends a cancelled sleep that is still waiting.
    private func cancel(id: Int) {
        let cancelled = state.withLock { state -> Sleeper? in
            guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
            return state.sleepers.remove(at: index)
        }
        cancelled?.continuation.resume(throwing: CancellationError())
    }

    /// Moves the clock on by `duration`, waking each sleep due on the way in deadline order and
    /// letting the main actor run after each, so a sleep a woken task starts within the span is
    /// woken too.
    public func advance(by duration: Duration) async {
        let target = now.advanced(by: duration)
        while let next = wakeNext(until: target) {
            next.continuation.resume()
            await settle()
        }
        state.withLock { $0.now = max($0.now, target) }
        await settle()
    }

    /// Moves the clock on from one sleep's deadline to the next, at most `budget` in all, until
    /// `condition` holds; returns whether it held. When no sleep is due within the budget, the
    /// awaited work is real, so it waits on real time, up to `timeout`, for the condition or a
    /// new sleep; with `stepping`, it moves the clock on by that step instead, for code that
    /// reads the clock while it polls on real time. The clock never jumps while real work could
    /// still change what is due.
    public func run(
        budget: Duration = .seconds(5), stepping step: Duration? = nil,
        timeout: Duration = .seconds(30), until condition: () -> Bool
    ) async -> Bool {
        let limit = now.advanced(by: budget)
        let real = ContinuousClock()
        let giveUp = real.now + timeout
        while !condition() {
            if let next = wakeNext(until: limit) {
                next.continuation.resume()
                await settle()
                continue
            }
            guard real.now < giveUp else { return condition() }
            if let step, now.advanced(by: step) <= limit {
                await advance(by: step)
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return true
    }

    /// Ends every sleep still waiting, as cancelled, for a test that is over: a task asleep on a
    /// clock no test will move again would hold what it captured, a coordinator and its store,
    /// until the process exits.
    public func stop() {
        let sleepers = state.withLock { state in
            defer { state.sleepers.removeAll() }
            return state.sleepers
        }
        for sleeper in sleepers {
            sleeper.continuation.resume(throwing: CancellationError())
        }
    }

    /// Removes the earliest sleep due by `target` and moves the clock to its deadline.
    private func wakeNext(until target: Instant) -> Sleeper? {
        state.withLock { state in
            guard
                let index = state.sleepers.indices.min(by: {
                    state.sleepers[$0].deadline < state.sleepers[$1].deadline
                }),
                state.sleepers[index].deadline <= target
            else { return nil }
            let sleeper = state.sleepers.remove(at: index)
            state.now = max(state.now, sleeper.deadline)
            return sleeper
        }
    }

    /// Lets the tasks a wake resumed run on the main actor before the clock moves again.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}
