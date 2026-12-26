import Dispatch
import Synchronization

// ADR 0007 D124
/// Lets the housekeeping go on or holds it between two files. It starts held.
public final class HousekeepingGate: Sendable {
    private enum State {
        case held, open, stopped
    }

    private let state = Mutex((now: State.held, waiting: [DispatchSemaphore]()))

    /// Makes a held gate.
    public init() {}

    /// Holds the housekeeping at its next file.
    public func hold() {
        change(to: .held)
    }

    /// Lets the housekeeping go on.
    public func open() {
        change(to: .open)
    }

    /// Ends the housekeeping at its next file, for good.
    public func stop() {
        change(to: .stopped)
    }

    // ADR 0007 D124
    func pass() -> Bool {
        while true {
            let turn = state.withLock { state -> DispatchSemaphore? in
                guard state.now == .held else { return nil }
                let turn = DispatchSemaphore(value: 0)
                state.waiting.append(turn)
                return turn
            }
            guard let turn else { return state.withLock { $0.now != .stopped } }
            turn.wait()
        }
    }

    private func change(to next: State) {
        let waiting = state.withLock { state -> [DispatchSemaphore] in
            guard state.now != .stopped else { return [] }
            state.now = next
            guard next != .held else { return [] }
            defer { state.waiting = [] }
            return state.waiting
        }
        for turn in waiting { turn.signal() }
    }
}
