import Foundation
import Synchronization
import Testing

// ADR 0013 D421
nonisolated final class ScanTurns: Sendable {
    private struct State {
        var free: Int
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    static let shared = ScanTurns(width: max(1, ProcessInfo.processInfo.activeProcessorCount - 1))
    // ADR 0013 D421
    @TaskLocal static var held: Set<ObjectIdentifier> = []

    let width: Int
    private let state: Mutex<State>

    init(width: Int) {
        self.width = width
        state = Mutex(State(free: width))
    }

    var running: Int { state.withLock { width - $0.free } }
    var waiting: Int { state.withLock { $0.waiting.count } }

    func run<Result>(_ work: @Sendable () async throws -> Result) async throws -> Result {
        let this = ObjectIdentifier(self)
        // ADR 0013 D421
        if Self.held.contains(this) { return try await work() }
        await withCheckedContinuation { (turn: CheckedContinuation<Void, Never>) in
            let now = state.withLock { state -> Bool in
                guard state.free > 0 else {
                    state.waiting.append(turn)
                    return false
                }
                state.free -= 1
                return true
            }
            if now { turn.resume() }
        }
        defer { handBack() }
        return try await Self.$held.withValue(Self.held.union([this])) { try await work() }
    }

    private func handBack() {
        let next = state.withLock { state -> CheckedContinuation<Void, Never>? in
            guard !state.waiting.isEmpty else {
                state.free += 1
                return nil
            }
            return state.waiting.removeFirst()
        }
        next?.resume()
    }
}

// ADR 0013 D421
nonisolated struct ScanTurn: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> ScanTurn? {
        testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test, testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        try await ScanTurns.shared.run { try await function() }
    }
}

extension Trait where Self == ScanTurn {
    nonisolated static var scan: Self { ScanTurn() }
}
