import AwaazCore
import AwaazMeetings
import AwaazSpeakers
import Dispatch
import Synchronization
import os

// ADR 0016 D14
final class SpeakerWorker {
    static let finishBudget: Duration = .seconds(5)

    nonisolated struct Deadline: Sendable {
        let passed: @Sendable () -> Bool
        let sleep: @Sendable () async throws -> Void
    }

    private nonisolated final class Discard: Sendable {
        private let value = Atomic<Bool>(false)

        var isSet: Bool { value.load(ordering: .sequentiallyConsistent) }

        func set() -> Bool {
            !value.exchange(true, ordering: .sequentiallyConsistent)
        }
    }

    // ADR 0016 D21
    private nonisolated final class Backlog: Sendable {
        private struct State {
            var queue = PieceQueue()
            var open = true
        }

        private let state = Mutex(State())
        private let wakes: AsyncStream<Void>
        private let wake: AsyncStream<Void>.Continuation

        init() {
            (wakes, wake) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        }

        func add(_ piece: PieceQueue.Piece) -> [PieceQueue.Piece] {
            let dropped = state.withLock { $0.open ? $0.queue.add(piece) : [] }
            wake.yield()
            return dropped
        }

        func next() async -> PieceQueue.Piece? {
            var wakes = wakes.makeAsyncIterator()
            repeat {
                if let piece = state.withLock({ $0.queue.next() }) { return piece }
            } while await wakes.next() != nil
            return state.withLock { $0.queue.next() }
        }

        func close() -> Double {
            let waiting = state.withLock { state in
                state.open = false
                return state.queue.seconds
            }
            wake.finish()
            return waiting
        }

        func discard() {
            state.withLock {
                $0.open = false
                _ = $0.queue.removeAll()
            }
            wake.finish()
        }
    }

    private let backlog: Backlog
    // ADR 0016 D25
    let heard: AsyncStream<LiveVoices>
    private let results: AsyncStream<SpeakerSorting>
    private let output: AsyncStream<SpeakerSorting>.Continuation
    private var task: Task<Void, Never>?
    private let qos: DispatchQoS.QoSClass
    private let discard = Discard()
    private var dropped: (start: Double, end: Double, seconds: Double)?

    var isRunning: Bool { task != nil }
    var canFinish: Bool { isRunning && !discard.isSet }

    // ADR 0013 D431
    init(
        voices: @escaping @Sendable () -> sending (any VoiceSorting)?,
        qos: DispatchQoS.QoSClass = .utility
    ) {
        let backlog = Backlog()
        let pieces = AsyncStream { await backlog.next() }
        let (results, output) = AsyncStream.makeStream(
            of: SpeakerSorting.self, bufferingPolicy: .bufferingNewest(1))
        let (heard, hearing) = AsyncStream.makeStream(
            of: LiveVoices.self, bufferingPolicy: .bufferingNewest(1))
        self.backlog = backlog
        self.heard = heard
        self.results = results
        self.output = output
        self.qos = qos
        task = Task(priority: TaskPriority(rawValue: UInt8(qos.rawValue.rawValue))) {
            [weak self, discard] in
            let sorting = await Self.sort(
                pieces, voices: voices, qos: qos, discard: discard, hearing: hearing)
            hearing.finish()
            if let sorting { output.yield(sorting) }
            backlog.discard()
            output.finish()
            self?.task = nil
        }
    }

    isolated deinit { cancel() }

    // ADR 0016 D21
    func offer(_ piece: PieceQueue.Piece) {
        let lost = backlog.add(piece)
        guard let first = lost.first, let last = lost.last else {
            reportDropped()
            return
        }
        let seconds = lost.reduce(0) { $0 + $1.duration }
        dropped = (
            dropped?.start ?? first.start, last.end, (dropped?.seconds ?? 0) + seconds
        )
    }

    // ADR 0016 D21
    private func reportDropped() {
        guard let dropped else { return }
        self.dropped = nil
        Logger.app.error(
            "speaker backlog over \(PieceQueue.limit, privacy: .public) s, dropped \(dropped.seconds, format: .fixed(precision: 1), privacy: .public) s from \(dropped.start, format: .fixed(precision: 1), privacy: .public) s to \(dropped.end, format: .fixed(precision: 1), privacy: .public) s of the call; its lines there stay unsorted"
        )
    }

    // ADR 0016 D16
    func awaitSorting(until deadline: Deadline) async -> SpeakerSorting? {
        guard !deadline.passed() else {
            cancel()
            return nil
        }
        let timeout = Task { [output] in
            do {
                try await deadline.sleep()
                guard !Task.isCancelled else { return }
                Logger.app.notice("speaker sorting deadline reached, the call lines stay unsorted")
                output.finish()
            } catch {}
        }
        defer { timeout.cancel() }
        reportDropped()
        let waiting = backlog.close()
        Logger.app.notice(
            "speaker backlog closed with \(waiting, format: .fixed(precision: 1), privacy: .public) s waiting"
        )
        var iterator = results.makeAsyncIterator()
        if let sorting = await iterator.next(), !deadline.passed() { return sorting }
        cancel()
        return nil
    }

    // ADR 0016 D16
    func cancel() {
        guard discard.set() else { return }
        reportDropped()
        backlog.discard()
        output.finish()
        if let task {
            DispatchQueue.global(qos: qos).async { task.cancel() }
        }
    }

    @concurrent
    private nonisolated static func sort(
        _ pieces: AsyncStream<PieceQueue.Piece>,
        voices: @escaping @Sendable () -> sending (any VoiceSorting)?, qos: DispatchQoS.QoSClass,
        discard: Discard, hearing: AsyncStream<LiveVoices>.Continuation
    ) async -> SpeakerSorting? {
        // ADR 0012 D65
        guard !discard.isSet, !Task.isCancelled,
            let voices = await Blocking.run(qos: qos, voices)
        else { return nil }
        do {
            var told = 0
            for await piece in pieces {
                guard !discard.isSet else { return nil }
                try Task.checkCancellation()
                try await voices.add(piece.samples, at: piece.start)
                // ADR 0016 D25
                if let live = await voices.voicesSoFar(), live.windows > told {
                    told = live.windows
                    hearing.yield(live)
                }
            }
            guard !discard.isSet else { return nil }
            try Task.checkCancellation()
            return try await voices.finish()
        } catch is CancellationError {
            return nil
        } catch {
            Logger.app.error("speaker pass failed, the call lines stay unsorted: \(error)")
            return nil
        }
    }
}

extension Clock where Duration == Swift.Duration {
    nonisolated func deadline(after duration: Duration) -> SpeakerWorker.Deadline {
        let deadline = now.advanced(by: duration)
        return SpeakerWorker.Deadline(
            passed: { self.now >= deadline },
            sleep: { try await self.sleep(until: deadline, tolerance: nil) })
    }
}
