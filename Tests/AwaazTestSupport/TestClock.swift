import Darwin
import Foundation
import Synchronization

// ADR 0013 D217
public nonisolated final class TestClock: Clock, Sendable {
    private let beforeRegistering: @Sendable () -> Void
    private let wakesLate: Bool
    private let startsLate: (@Sendable (String) async -> Void)?
    private let afterLastWake: @Sendable (TestClock, Instant) -> Void

    // ADR 0013 D218
    public init(
        beforeRegistering: @escaping @Sendable () -> Void = {}, wakesLate: Bool = false,
        startsLate: (@Sendable (String) async -> Void)? = nil,
        afterLastWake: @escaping @Sendable (TestClock, Instant) -> Void = { _, _ in }
    ) {
        self.beforeRegistering = beforeRegistering
        self.wakesLate = wakesLate
        self.startsLate = startsLate
        self.afterLastWake = afterLastWake
    }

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
        let setBy: [NSNumber]
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [Sleeper] = []
        var nextID = 0
        var woken = 0
        var advancing = 0
        var lateWakes: [CheckedContinuation<Void, Never>] = []
        var stopped = false
        var sleepWaiters: [(deadline: Instant, waiter: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    public var now: Instant { state.withLock { $0.now } }

    public var minimumResolution: Duration { .zero }

    public var sleeping: Int { state.withLock { $0.sleepers.count } }

    public var woken: Int { state.withLock { $0.woken } }

    public var deadlines: [Instant] { state.withLock { $0.sleepers.map(\.deadline) } }

    // ADR 0013 D390
    public var pending: [String] {
        let (now, sleepers) = state.withLock { ($0.now, $0.sleepers) }
        return sleepers.map {
            "due in \(now.duration(to: $0.deadline)), set by \(Self.caller($0.setBy))"
        }
    }

    static func caller(_ addresses: [NSNumber]) -> String {
        for address in addresses {
            var info = Dl_info()
            guard let pointer = UnsafeRawPointer(bitPattern: address.uintValue),
                dladdr(pointer, &info) != 0, let name = info.dli_sname, let file = info.dli_fname,
                !String(cString: file).hasPrefix("/usr/lib/")
            else { continue }
            let text = demangled(name)
            guard !text.contains("Swift.Clock.sleep"), !text.contains("AwaazTestSupport.TestClock.")
            else { continue }
            let plain = text.replacing(#/\((\w+) in _\w+\)/#) { String($0.output.1) }
            let qualified = plain.matches(of: #/[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)+/#).map {
                String($0.output)
            }
            return qualified.first { !$0.hasPrefix("Swift.") } ?? text
        }
        return "unknown"
    }

    typealias Demangle =
        @convention(c) (
            UnsafePointer<CChar>?, Int, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<Int>?,
            UInt32
        ) -> UnsafeMutablePointer<CChar>?

    static func demangled(_ mangled: UnsafePointer<CChar>) -> String {
        guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_demangle"),
            let demangled = unsafeBitCast(found, to: Demangle.self)(
                mangled, strlen(mangled), nil, nil, 0)
        else { return String(cString: mangled) }
        defer { free(demangled) }
        return String(cString: demangled)
    }

    // ADR 0013 D435
    public func untilSleeping(until deadline: Instant) async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let asleep = state.withLock { state -> Bool in
                guard !state.sleepers.contains(where: { $0.deadline == deadline }) else {
                    return true
                }
                state.sleepWaiters.append((deadline: deadline, waiter: waiter))
                return false
            }
            if asleep { waiter.resume() }
        }
    }

    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        let setBy = Thread.callStackReturnAddresses
        let due = await started(until: deadline, setBy: setBy)
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, any Error>) in
                register(id: id, deadline: due, continuation: continuation, setBy: setBy)
            }
        } onCancel: {
            cancel(id: id)
        }
        if wakesLate { await returnAfterAdvancing() }
    }

    // ADR 0013 D409
    private func started(until deadline: Instant, setBy: [NSNumber]) async -> Instant {
        guard let startsLate else { return deadline }
        let length = now.duration(to: deadline)
        await startsLate(Self.caller(setBy))
        return now.advanced(by: length)
    }

    // ADR 0013 D408
    private func returnAfterAdvancing() async {
        await withCheckedContinuation { (wake: CheckedContinuation<Void, Never>) in
            let free = state.withLock { state -> Bool in
                guard state.advancing > 0 else { return true }
                state.lateWakes.append(wake)
                return false
            }
            if free { wake.resume() }
        }
    }

    private func register(
        id: Int, deadline: Instant, continuation: CheckedContinuation<Void, any Error>,
        setBy: [NSNumber]
    ) {
        // ADR 0013 D218
        beforeRegistering()
        let (ended, asleep) = state.withLock {
            state -> (Result<Void, any Error>?, [CheckedContinuation<Void, Never>]) in
            if Task.isCancelled || state.stopped { return (.failure(CancellationError()), []) }
            guard state.now < deadline else { return (.success(()), []) }
            state.sleepers.append(
                Sleeper(id: id, deadline: deadline, continuation: continuation, setBy: setBy))
            defer { state.sleepWaiters.removeAll { $0.deadline == deadline } }
            return (nil, state.sleepWaiters.filter { $0.deadline == deadline }.map(\.waiter))
        }
        if let ended { continuation.resume(with: ended) }
        for waiter in asleep { waiter.resume() }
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
        let target = state.withLock { state -> Instant in
            state.advancing += 1
            return state.now.advanced(by: duration)
        }
        while let next = wakeNext(until: target, movingThere: true) {
            next.continuation.resume()
            await settle()
        }
        afterLastWake(self, target)
        await settle()
        let late = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.advancing -= 1
            guard state.advancing == 0 else { return [] }
            defer { state.lateWakes.removeAll() }
            return state.lateWakes
        }
        for wake in late { wake.resume() }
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
            if let next = wakeNext(until: limit, movingThere: false) {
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
            state.stopped = true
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

    private func wakeNext(until target: Instant, movingThere: Bool) -> Sleeper? {
        state.withLock { state in
            guard
                let index = state.sleepers.indices.min(by: {
                    state.sleepers[$0].deadline < state.sleepers[$1].deadline
                }),
                state.sleepers[index].deadline <= target
            else {
                if movingThere { state.now = max(state.now, target) }
                return nil
            }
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
