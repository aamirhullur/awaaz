import AwaazCore
import AwaazSpeech
import Foundation
import Observation
import os

import enum AwaazRemote.TranscribeFailure

// ADR 0001 D80
@Observable
final class RecognizerLine {
    // ADR 0001 D66
    enum RecognizerHolder: Equatable {
        case nobody
        case takes
        case remote
    }

    enum PieceOutcome: Equatable {
        case heard(HeardPiece)
        case busy
        case preparing
        // ADR 0001 D74
        case stuck
        case failed(String)
    }

    // ADR 0001 D74
    private enum PutAway {
        case running
        case stuck
    }

    // ADR 0001 D75
    private struct RemoteRequest {
        let id: UUID
        let hearing: Task<Void, Never>
        let answer: AsyncStream<Result<FileFeed.Heard, TranscribeFailure>>.Continuation
    }

    // ADR 0001 D66
    private(set) var recognizerHolder = RecognizerHolder.nobody
    // ADR 0001 D74
    private var putAways: [UUID: PutAway] = [:]
    var recognizerStuck: Bool { putAways.values.contains(.stuck) }
    @ObservationIgnored private(set) var piecesAwaitingPutAway = 0
    // ADR 0001 D76
    @ObservationIgnored private(set) var turnsWaitingForRecognizer = 0
    // ADR 0001 D28
    @ObservationIgnored private var turns: Task<Void, Never>?
    @ObservationIgnored private var remote: RemoteRequest? {
        didSet { holdRecognizer() }
    }
    // ADR 0001 D75
    @ObservationIgnored private var meetingsEnding = 0
    // ADR 0001 D75
    @ObservationIgnored private var remotesPuttingAway: Set<UUID> = []
    @ObservationIgnored var takesHold = false {
        didSet { holdRecognizer() }
    }
    @ObservationIgnored private let recognizer: any SpeechRecognizing
    @ObservationIgnored private let pieces: (any PieceHearing)?
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let releaseDeadline: Duration
    @ObservationIgnored private let logger = Logger.app

    init(
        recognizer: any SpeechRecognizing, pieces: (any PieceHearing)?,
        clock: any Clock<Duration>, releaseDeadline: Duration
    ) {
        self.recognizer = recognizer
        self.pieces = pieces
        self.clock = clock
        self.releaseDeadline = releaseDeadline
    }

    // ADR 0001 D28
    func join() -> Turn {
        Turn.join(&turns)
    }

    private func holdRecognizer() {
        let holder: RecognizerHolder =
            if takesHold { .takes } else if remote != nil { .remote } else { .nobody }
        if holder != recognizerHolder { recognizerHolder = holder }
    }

    // ADR 0001 D75
    var acceptsRemoteRequest: Bool {
        recognizerHolder == .nobody && meetingsEnding == 0 && remotesPuttingAway.isEmpty
    }

    // ADR 0001 D75
    func hear(
        audio: Int32, locale: Locale, vocabulary words: [String],
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async -> Result<FileFeed.Heard, TranscribeFailure> {
        // ADR 0001 D76
        guard !recognizerStuck else { return .failure(.stuck) }
        guard acceptsRemoteRequest else { return .failure(.busy) }
        let own = fcntl(audio, F_DUPFD_CLOEXEC, 0)
        guard own >= 0 else {
            let failed = errno
            guard failed != EBADF else { return .failure(.fileUnreadable) }
            logger.error(
                "remote request could not copy its file descriptor: errno \(failed, privacy: .public)"
            )
            return .failure(.internal)
        }
        let turn = join()
        let (answers, answer) = AsyncStream.makeStream(
            of: Result<FileFeed.Heard, TranscribeFailure>.self)
        let (lengths, length) = AsyncStream.makeStream(of: Duration.self)
        let id = UUID()
        let hearing = Task { [recognizer] in
            // ADR 0001 D76
            let free = await recognizerFree(after: turn.previous)
            var heard = Result<FileFeed.Heard, TranscribeFailure>.failure(
                free ? .cancelled : .stuck)
            if free, !Task.isCancelled {
                heard = await FileFeed.hear(
                    audio: own, with: recognizer, locale: locale, vocabulary: words,
                    began: { length.yield($0) }, updates: updates)
            }
            length.finish()
            close(own)
            turn.done.finish()
            // ADR 0001 D77
            if remote?.id == id { remote = nil }
            answer.yield(heard)
            answer.finish()
        }
        let request = RemoteRequest(id: id, hearing: hearing, answer: answer)
        remote = request
        // ADR 0001 D77
        let deadline = Task { [clock, releaseDeadline, logger] in
            var opened = lengths.makeAsyncIterator()
            guard let audio = await opened.next() else { return }
            try? await clock.sleep(for: audio + releaseDeadline)
            guard !Task.isCancelled, remote?.id == request.id else { return }
            logger.error(
                "remote request \(request.id, privacy: .public) did not end \(releaseDeadline.seconds, format: .fixed(precision: 0), privacy: .public) s past its audio, cancelling it"
            )
            handOverRemote(answering: .stuck)
        }
        var answered: Result<FileFeed.Heard, TranscribeFailure>?
        for await first in answers {
            answered = first
            break
        }
        deadline.cancel()
        if answered == nil, remote?.id == request.id { handOverRemote() }
        return answered ?? .failure(.cancelled)
    }

    // ADR 0001 D67
    // ADR 0001 D75
    // ADR 0001 D77
    @discardableResult
    func handOverRemote(answering failure: TranscribeFailure = .cancelled) -> UUID? {
        guard let request = remote else { return nil }
        remote = nil
        request.hearing.cancel()
        request.answer.yield(.failure(failure))
        request.answer.finish()
        remotesPuttingAway.insert(request.id)
        let since = ContinuousClock.now
        let given = Task { [logger, hearing = request.hearing, id = request.id] in
            await hearing.value
            remotesPuttingAway.remove(id)
            logger.notice(
                "remote request \(id, privacy: .public) ended its turn \((ContinuousClock.now - since).milliseconds, privacy: .public) ms after it was cancelled"
            )
        }
        _ = puttingAway(request.id, of: "remote request", until: given)
        return request.id
    }

    // ADR 0001 D75
    func endingMeeting(_ hearRest: () async -> Void) async {
        meetingsEnding += 1
        defer { meetingsEnding -= 1 }
        if let request = handOverRemote() {
            logger.notice("a meeting's end cancels remote request \(request, privacy: .public)")
        }
        await hearRest()
    }

    // ADR 0001 D71
    // ADR 0001 D72
    func hear(piece samples: [Float]) async -> PieceOutcome {
        guard recognizerHolder == .nobody else { return .busy }
        guard let pieces else { return .preparing }
        if await allPutAway() == .stuck { return .stuck }
        guard !Task.isCancelled, recognizerHolder == .nobody else { return .busy }
        do {
            return .heard(try await pieces.hear(piece: samples))
        } catch RecognitionError.alreadyRunning {
            return .busy
        } catch RecognitionError.modelsPreparing {
            return .preparing
        } catch {
            return .failed(String(describing: error))
        }
    }

    // ADR 0001 D74
    private func allPutAway() async -> PutAway? {
        piecesAwaitingPutAway += 1
        defer { piecesAwaitingPutAway -= 1 }
        for await putAways in Observations({ self.putAways }) {
            if putAways.values.contains(.stuck) { return .stuck }
            if putAways.isEmpty { return nil }
        }
        return .running
    }

    // ADR 0001 D76
    func recognizerFree(after earlier: Task<Void, Never>?) async -> Bool {
        turnsWaitingForRecognizer += 1
        defer { turnsWaitingForRecognizer -= 1 }
        guard let earlier, !recognizerStuck else { return !recognizerStuck }
        let waited = Task {
            let (ends, end) = AsyncStream.makeStream(of: Void.self)
            Task {
                await earlier.value
                end.finish()
            }
            let stuck = Task {
                for await stuck in Observations({ self.recognizerStuck }) where stuck { break }
                end.finish()
            }
            for await _ in ends {}
            stuck.cancel()
        }
        await waited.value
        return !recognizerStuck
    }

    // ADR 0001 D74
    func puttingAway(
        _ id: UUID, of user: String, until end: Task<Void, Never>
    ) -> Task<Void, Never> {
        putAways[id] = .running
        let stuck = Task { [clock, releaseDeadline, logger] in
            try? await clock.sleep(for: releaseDeadline)
            guard !Task.isCancelled, putAways[id] == .running else { return }
            logger.error(
                "\(user, privacy: .public) \(id, privacy: .public) was not put away \(releaseDeadline.seconds, format: .fixed(precision: 0), privacy: .public) s after it ended: the recognizer is stuck, and meeting pieces stop waiting for it"
            )
            putAways[id] = .stuck
        }
        return Task { [logger] in
            await end.value
            stuck.cancel()
            if putAways[id] == .stuck {
                logger.notice(
                    "\(user, privacy: .public) \(id, privacy: .public) was put away after all")
            }
            putAways[id] = nil
        }
    }

    // ADR 0017 D16
    func piecesReady() async -> Bool {
        await pieces?.piecesReady() ?? false
    }
}
