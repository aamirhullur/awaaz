import AwaazAudio
import Synchronization

public final class FakeInputUse: InputUseWatching {
    private struct State {
        var use: AudioUse
        var watchers: [Int: AsyncStream<AudioUse>.Continuation] = [:]
        var next = 0
    }

    private let state: Mutex<State>

    public init(_ apps: Set<String> = [], playing: Set<String> = []) {
        state = Mutex(State(use: AudioUse(recording: apps, playing: playing, unheard: apps)))
    }

    public var watchers: Int { state.withLock { $0.watchers.count } }

    public func changes() -> AsyncStream<AudioUse> {
        let (stream, continuation) = AsyncStream<AudioUse>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { state in
            defer { state.next += 1 }
            state.watchers[state.next] = continuation
            continuation.yield(state.use)
            return state.next
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.state.withLock { $0.watchers.removeValue(forKey: id) }
        }
        return stream
    }

    public func post(_ apps: Set<String>, playing: Set<String> = [], unheard: Set<String> = []) {
        state.withLock { state in
            let use = AudioUse(
                recording: apps, playing: playing, unheard: state.use.unheard.union(unheard))
            guard use != state.use else { return }
            state.use = use
            for watcher in state.watchers.values {
                watcher.yield(use)
            }
        }
    }
}
