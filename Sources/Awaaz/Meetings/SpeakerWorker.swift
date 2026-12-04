import AwaazMeetings
import AwaazSpeakers
import os

// ADR 0016 D14
final class SpeakerWorker {
    static let pendingPieces = 8
    static let finishBudget: Duration = .seconds(5)

    nonisolated struct Deadline: Sendable {
        let passed: @Sendable () -> Bool
        let sleep: @Sendable () async throws -> Void
    }

    private let input: AsyncStream<PieceQueue.Piece>.Continuation
    private let results: AsyncStream<SpeakerSorting>
    private let output: AsyncStream<SpeakerSorting>.Continuation
    private var task: Task<Void, Never>?
    private var discarded = false

    var isRunning: Bool { task != nil }
    var canFinish: Bool { isRunning && !discarded }

    init(voices: @escaping @Sendable () -> (any VoiceSorting)?) {
        let (pieces, input) = AsyncStream.makeStream(
            of: PieceQueue.Piece.self, bufferingPolicy: .bufferingOldest(Self.pendingPieces))
        let (results, output) = AsyncStream.makeStream(
            of: SpeakerSorting.self, bufferingPolicy: .bufferingNewest(1))
        self.input = input
        self.results = results
        self.output = output
        task = Task(priority: .utility) { [weak self] in
            if let sorting = await Self.sort(pieces, voices: voices) {
                output.yield(sorting)
            }
            input.finish()
            output.finish()
            self?.task = nil
        }
    }

    isolated deinit { cancel() }

    func offer(_ piece: PieceQueue.Piece) {
        if case .dropped = input.yield(piece) {
            Logger.app.notice("speaker backlog full, the call lines stay unsorted")
            cancel()
        }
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
        input.finish()
        var iterator = results.makeAsyncIterator()
        if let sorting = await iterator.next(), !deadline.passed() { return sorting }
        cancel()
        return nil
    }

    func cancel() {
        discarded = true
        input.finish()
        output.finish()
        task?.cancel()
    }

    @concurrent
    private nonisolated static func sort(
        _ pieces: AsyncStream<PieceQueue.Piece>,
        voices: @Sendable () -> (any VoiceSorting)?
    ) async -> SpeakerSorting? {
        guard !Task.isCancelled, let voices = voices() else { return nil }
        do {
            for await piece in pieces {
                try Task.checkCancellation()
                try await voices.add(piece.samples, at: piece.start)
            }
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
    nonisolated func speakerDeadline(after duration: Duration) -> SpeakerWorker.Deadline {
        let deadline = now.advanced(by: duration)
        return SpeakerWorker.Deadline(
            passed: { self.now >= deadline },
            sleep: { try await self.sleep(until: deadline, tolerance: nil) })
    }
}
