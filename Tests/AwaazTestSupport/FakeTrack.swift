import AwaazAudio
import Synchronization

public final class FakeTrack: TrackCapturing {
    private struct State {
        var continuation: AsyncStream<CapturedBuffer>.Continuation?
        var starts = 0
        var stops = 0
        var holding = false
        var held: [CheckedContinuation<Void, Never>] = []
        var failures: Int
    }

    private let state: Mutex<State>
    private let failure: CaptureError?

    public init(failing failure: CaptureError? = nil, times: Int = .max) {
        self.failure = failure
        state = Mutex(State(failures: times))
    }

    public var starts: Int { state.withLock { $0.starts } }
    public var stops: Int { state.withLock { $0.stops } }
    public var isRunning: Bool { state.withLock { $0.continuation != nil } }

    public func start() async throws -> AsyncStream<CapturedBuffer> {
        if let failure,
            state.withLock({ state in
                guard state.failures > 0 else { return false }
                state.failures -= 1
                return true
            })
        {
            throw failure
        }
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let started = state.withLock { state -> Bool in
            guard state.continuation == nil else { return false }
            state.continuation = continuation
            state.starts += 1
            return true
        }
        guard started else { throw CaptureError.alreadyRunning }
        return stream
    }

    public func holdStops() {
        state.withLock { $0.holding = true }
    }

    public func releaseStops() {
        let held = state.withLock { state in
            state.holding = false
            defer { state.held = [] }
            return state.held
        }
        for stop in held {
            stop.resume()
        }
    }

    public func stop() async {
        if state.withLock({ $0.holding }) {
            await withCheckedContinuation { stop in
                let held = state.withLock { state in
                    guard state.holding else { return false }
                    state.held.append(stop)
                    return true
                }
                if !held { stop.resume() }
            }
        }
        let continuation = state.withLock { state -> AsyncStream<CapturedBuffer>.Continuation? in
            guard let continuation = state.continuation else { return nil }
            state.continuation = nil
            state.stops += 1
            return continuation
        }
        continuation?.finish()
    }

    public func deliver(_ buffer: CapturedBuffer) {
        state.withLock { $0.continuation }?.yield(buffer)
    }

    public func end() {
        state.withLock { state in
            defer { state.continuation = nil }
            return state.continuation
        }?.finish()
    }
}
