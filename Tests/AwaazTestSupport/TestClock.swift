import Synchronization

// ADR 0013 D217
public nonisolated final class TestClock: Clock, Sendable {
    public init() {}

    public struct Instant: InstantProtocol {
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
        var woken = 0
    }

    private let state = Mutex(State())

    public var now: Instant { state.withLock { $0.now } }

    public var minimumResolution: Duration { .zero }

    public var sleeping: Int { state.withLock { $0.sleepers.count } }

    public var woken: Int { state.withLock { $0.woken } }

    public var deadlines: [Instant] { state.withLock { $0.sleepers.map(\.deadline) } }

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

    private func register(
        id: Int, deadline: Instant, continuation: CheckedContinuation<Void, any Error>
    ) {
        // ADR 0013 D218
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

    private func cancel(id: Int) {
        let cancelled = state.withLock { state -> Sleeper? in
            guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else { return nil }
            return state.sleepers.remove(at: index)
        }
        cancelled?.continuation.resume(throwing: CancellationError())
    }

    // ADR 0013 D219
    public func advance(by duration: Duration) async {
        let target = now.advanced(by: duration)
        while let next = wakeNext(until: target) {
            next.continuation.resume()
            await settle()
        }
        state.withLock { $0.now = max($0.now, target) }
        await settle()
    }

    // ADR 0013 D220
    public func run(
        budget: Duration = .seconds(5), stepping step: Duration? = nil,
        until condition: () -> Bool
    ) async -> Bool {
        let limit = now.advanced(by: budget)
        let real = ContinuousClock()
        let giveUp = real.now + realWorkGiveUp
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

    // ADR 0013 D221
    public func stop() {
        let sleepers = state.withLock { state in
            defer { state.sleepers.removeAll() }
            return state.sleepers
        }
        for sleeper in sleepers {
            sleeper.continuation.resume(throwing: CancellationError())
        }
    }

    public func advanceWithoutWaking(by duration: Duration) {
        state.withLock { $0.now = $0.now.advanced(by: duration) }
    }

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
            state.woken += 1
            return sleeper
        }
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}
