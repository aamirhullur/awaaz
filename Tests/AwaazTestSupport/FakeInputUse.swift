import AwaazAudio
import Synchronization

public final class FakeInputUse: InputUseWatching {
    private struct State {
        var apps: Set<String>
        var watchers: [Int: AsyncStream<Set<String>>.Continuation] = [:]
        var next = 0
    }

    private let state: Mutex<State>

    public init(_ apps: Set<String> = []) {
        state = Mutex(State(apps: apps))
    }

    public var watchers: Int { state.withLock { $0.watchers.count } }

    public func changes() -> AsyncStream<Set<String>> {
        let (stream, continuation) = AsyncStream<Set<String>>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { state in
            defer { state.next += 1 }
            state.watchers[state.next] = continuation
            continuation.yield(state.apps)
            return state.next
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.state.withLock { $0.watchers.removeValue(forKey: id) }
        }
        return stream
    }

    public func post(_ apps: Set<String>) {
        state.withLock { state in
            guard apps != state.apps else { return }
            state.apps = apps
            for watcher in state.watchers.values {
                watcher.yield(apps)
            }
        }
    }
}
