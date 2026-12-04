import Synchronization
import os

final class TrackCapture<Target: Equatable & Sendable>: Sendable {
    private struct Running {
        let feed: SourceSwitch<Target>
        let follow: Task<Void, Never>
    }

    private enum Phase {
        case idle
        case active(Running)
        case stopping(SourceSwitch<Target>, Task<Void, Never>)
    }

    private let state = Mutex(Phase.idle)
    private let name: String
    private let open: SourceSwitch<Target>.Opener

    init(_ name: String, open: @escaping SourceSwitch<Target>.Opener) {
        self.name = name
        self.open = open
    }

    deinit {
        let run = state.withLock { phase -> Running? in
            guard case .active(let run) = phase else { return nil }
            return run
        }
        if let run {
            run.feed.stopFollowing()
            run.follow.cancel()
            Task {
                await run.follow.value
                await run.feed.end()
            }
        }
    }

    // ADR 0003 D189
    private static var capacity: Int { Int((30 / ChunkAssembler.bufferSeconds).rounded()) }

    func start<Change: Sendable>(
        watching changes: @escaping @Sendable () -> AsyncStream<Change>,
        begin:
            @escaping @Sendable (SourceSwitch<Target>, Change) async throws(CaptureError) -> Void,
        target: @escaping @Sendable (Change) -> Target?
    ) async throws -> AsyncStream<CapturedBuffer> {
        try Task.checkCancellation()
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream(
            bufferingPolicy: .bufferingNewest(Self.capacity))
        let feed = SourceSwitch(
            name, into: CaptureStream(into: continuation, meetingTrack: true), open: open)
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation {
                    (started: CheckedContinuation<Void, any Error>) in
                    state.withLock { phase in
                        guard !Task.isCancelled else {
                            started.resume(throwing: CancellationError())
                            return
                        }
                        guard case .idle = phase else {
                            started.resume(throwing: CaptureError.alreadyRunning)
                            return
                        }
                        // ADR 0003 D189
                        let follow = Task {
                            var updates = changes().makeAsyncIterator()
                            do {
                                let initial = await updates.next()
                                try Task.checkCancellation()
                                guard let initial else {
                                    throw CaptureError.engineFailed("no initial track source list")
                                }
                                try await begin(feed, initial)
                                try Task.checkCancellation()
                                started.resume()
                            } catch {
                                started.resume(throwing: error)
                                return
                            }
                            while let update = await updates.next(), !Task.isCancelled {
                                feed.follow(target(update))
                            }
                        }
                        phase = .active(Running(feed: feed, follow: follow))
                    }
                }
                try Task.checkCancellation()
                guard
                    state.withLock({ phase in
                        guard case .active(let run) = phase else { return false }
                        return run.feed === feed
                    })
                else { throw CancellationError() }
            } onCancel: {
                _ = self.beginStop(only: feed)
            }
        } catch {
            await beginStop(only: feed)?.value
            try Task.checkCancellation()
            throw error
        }
        return stream
    }

    func beginStop(only feed: SourceSwitch<Target>? = nil) -> Task<Void, Never>? {
        state.withLock { phase in
            switch phase {
            case .active(let run) where feed == nil || feed === run.feed:
                run.feed.stopFollowing()
                run.follow.cancel()
                let stopped = Task { [self] in
                    await run.follow.value
                    await run.feed.end()
                    Log.audio.notice("\(self.name, privacy: .public) track stopped")
                    state.withLock { $0 = .idle }
                }
                phase = .stopping(run.feed, stopped)
                return stopped
            case .stopping(let current, let stopped) where feed == nil || feed === current:
                return stopped
            default:
                return nil
            }
        }
    }
}
