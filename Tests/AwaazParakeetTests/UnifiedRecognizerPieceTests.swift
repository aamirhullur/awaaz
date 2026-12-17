import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazSpeech
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

private actor ScriptedWhole: WholeTakeHearing {
    let gate = Gate()
    private let tokens: [TokenTiming]
    private let holdsFirst: Bool
    private let failure: RecognitionError?
    private(set) var heard: [Int] = []
    private(set) var mostAtOnce = 0
    private var inEngine = 0

    init(
        _ tokens: [TokenTiming] = [], holdsFirst: Bool = false, failure: RecognitionError? = nil
    ) {
        self.tokens = tokens
        self.holdsFirst = holdsFirst
        self.failure = failure
    }

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        heard.append(samples.count)
        inEngine += 1
        mostAtOnce = max(mostAtOnce, inEngine)
        defer { inEngine -= 1 }
        if holdsFirst { await gate.enter() }
        if let failure { throw failure }
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: tokens.map(\.token).joined(), tokenTimings: tokens)
    }
}

private final class WholeLoads: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

@Suite struct UnifiedRecognizerPieceTests {
    private static let english = Locale(identifier: "en_US")

    private func token(
        _ text: String, _ start: Double, _ end: Double, confidence: Float = 1
    ) -> TokenTiming {
        TokenTiming(
            token: text, tokenId: 0, startTime: start, endTime: end, confidence: confidence)
    }

    private func piece(seconds: Double) -> [Float] {
        [Float](repeating: 0.1, count: Int(seconds * SpeechAudio.sampleRate))
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-piece-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        return url
    }

    private func recognizer(
        in folder: URL, loadWhole: @escaping UnifiedRecognizer.WholeLoad
    ) -> UnifiedRecognizer {
        UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in LiveUnifiedEngine(config: latency.config) },
            loadWhole: loadWhole)
    }

    private func loaded(_ whole: ScriptedWhole, in folder: URL) async -> UnifiedRecognizer {
        let recognizer = recognizer(in: folder, loadWhole: { @concurrent _ in whole })
        await recognizer.warmUp()
        return recognizer
    }

    private func streaming(
        _ whole: ScriptedWhole, encoder: Gate, in folder: URL
    ) async throws -> UnifiedRecognizer {
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        let recognizer = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: HeldEncoder(gate: encoder), vocab: vocab)
            },
            loadWhole: { @concurrent _ in whole })
        await recognizer.warmUp()
        return recognizer
    }

    private func spoken(seconds: Double) -> CapturedBuffer {
        let frames = AVAudioFrameCount(seconds * SpeechAudio.sampleRate)
        let format = AVAudioFormat(
            standardFormatWithSampleRate: SpeechAudio.sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let channel = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            channel[frame] =
                0.3 * Float(sin(2 * Double.pi * 200 * Double(frame) / SpeechAudio.sampleRate))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: SpeechAudio.sampleRate),
            level: AudioLevel(measuring: buffer))
    }

    private func finishWhileBlocked(
        unblock: () async -> Void, operation: @escaping @Sendable () async throws -> Void
    ) async throws -> Result<Void, any Error> {
        let finished = Mutex(false)
        let task = Task {
            defer { finished.withLock { $0 = true } }
            try await operation()
        }
        let completed = await eventually { finished.withLock { $0 } }
        if !completed {
            task.cancel()
            await unblock()
        }
        try #require(completed, "operation finished before unblocking")
        return await task.result
    }

    @Test func aPieceIsHeardAsWordsWithTheirTimesAndLeastSureToken() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([
            token(" Fet", 0.32, 0.4, confidence: 0.9), token("an", 0.4, 0.48, confidence: 0.6),
            token(" said", 0.8, 0.88, confidence: 0.95), token(" hi", 1.2, 1.28),
            token(".", 1.28, 1.36, confidence: 0.97),
        ])
        let recognizer = await loaded(whole, in: folder)

        let heard = try await recognizer.hear(piece: piece(seconds: 2))

        #expect(
            heard.words == [
                HeardPiece.Word(text: "Fetan", start: 0.32, end: 0.48, confidence: 0.6),
                HeardPiece.Word(text: "said", start: 0.8, end: 0.88, confidence: 0.95),
                HeardPiece.Word(text: "hi.", start: 1.2, end: 1.36, confidence: 0.97),
            ])
        #expect(heard.text == "Fetan said hi.")
        #expect(await whole.heard == [32_000 + 4_800], "0.3 s of padding")
    }

    @Test func aWordHeardInThePaddingEndsWithThePiece() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" so", 0.4, 0.48), token(" late", 1.12, 1.2)])
        let recognizer = await loaded(whole, in: folder)

        let heard = try await recognizer.hear(piece: piece(seconds: 1))

        #expect(heard.words.map(\.start) == [0.4, 1])
        #expect(heard.words.map(\.end) == [0.48, 1])
    }

    @Test func aPieceWhileATakeRunsIsRefusedAtOnce() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)])
        let recognizer = await loaded(whole, in: folder)

        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        let samples = piece(seconds: 1)
        let refused = try await finishWhileBlocked(unblock: { await recognizer.cancel() }) {
            _ = try await recognizer.hear(piece: samples)
        }
        #expect(throws: RecognitionError.alreadyRunning) { try refused.get() }
        #expect(await whole.heard.isEmpty)

        await recognizer.cancel()
        #expect(try await recognizer.hear(piece: samples).text == "hi")
    }

    @Test func aPieceBeforeTheWholeTakeEngineLoadsIsRefusedAndLoadsNothing() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let loads = WholeLoads()
        let held = Gate()
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)])
        let recognizer = recognizer(
            in: folder,
            loadWhole: { @concurrent _ in
                loads.add()
                await held.enter()
                return whole
            })

        let samples = piece(seconds: 1)
        let unloaded = try await finishWhileBlocked(unblock: { await held.release() }) {
            _ = try await recognizer.hear(piece: samples)
        }
        #expect(throws: RecognitionError.modelsPreparing) { try unloaded.get() }
        #expect(loads.value == 0)

        await recognizer.setWholeTake(true)
        let entered = await eventually { await held.windows > 0 }
        guard entered else {
            await held.release()
            try #require(entered, "whole-take load entered the gate")
            return
        }
        let loading = try await finishWhileBlocked(unblock: { await held.release() }) {
            _ = try await recognizer.hear(piece: samples)
        }
        #expect(throws: RecognitionError.modelsPreparing) { try loading.get() }
        #expect(loads.value == 1)
        #expect(await whole.heard.isEmpty)
        await held.release()
        await recognizer.warmUp()
    }

    @Test func piecesAreReadyOnceARunningLoadEndsAndNeverWithoutOne() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let loads = WholeLoads()
        let held = Gate()
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)])
        let recognizer = recognizer(
            in: folder,
            loadWhole: { @concurrent _ in
                loads.add()
                await held.enter()
                return whole
            })

        #expect(await recognizer.piecesReady() == false)
        #expect(loads.value == 0, "asking starts no load")

        await recognizer.setWholeTake(true)
        let entered = await eventually { await held.windows > 0 }
        guard entered else {
            await held.release()
            try #require(entered, "whole-take load entered the gate")
            return
        }
        let ready = Task { await recognizer.piecesReady() }
        await held.release()
        #expect(await ready.value)
        #expect(try await recognizer.hear(piece: piece(seconds: 1)).text == "hi")
        #expect(loads.value == 1)
    }

    @Test func aCancelledPieceThrowsAndTheNextPieceIsHeard() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = await loaded(whole, in: folder)

        let first = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let entered = await eventually { await whole.gate.windows > 0 }
        first.cancel()
        await whole.gate.release()
        let result = await first.result
        try #require(entered, "piece entered the engine")
        #expect(throws: CancellationError.self) { try result.get() }

        #expect(try await recognizer.hear(piece: piece(seconds: 1)).text == "hi")
        #expect(await whole.heard.count == 2)
    }

    @Test func aTakeStartsWhileAPieceIsInTheEngine() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = await loaded(whole, in: folder)

        let heard = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let entered = await eventually { await whole.gate.windows > 0 }
        do {
            try #require(entered, "piece entered the engine")
            let start = try await finishWhileBlocked(unblock: { await whole.gate.release() }) {
                _ = try await recognizer.start(locale: Self.english, vocabulary: [])
            }
            try start.get()
        } catch {
            heard.cancel()
            await whole.gate.release()
            _ = await heard.result
            throw error
        }
        await whole.gate.release()

        let result = await heard.result
        await recognizer.cancel()
        #expect(try result.get().text == "hi")
    }

    @Test func aTakesWholeTakePassNeverRunsBesideAPieceInTheEngine() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let encoder = Gate()
        let recognizer = try await streaming(whole, encoder: encoder, in: folder)

        let heard = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let entered = await eventually { await whole.gate.windows > 0 }
        let finished: Task<String, any Error>
        do {
            try #require(entered, "piece entered the engine")
            _ = try await recognizer.start(locale: Self.english, vocabulary: [])
            await recognizer.feed(spoken(seconds: 1))
            finished = Task { try await recognizer.finish() }
        } catch {
            await whole.gate.release()
            _ = await heard.result
            throw error
        }
        for await _ in encoder.firstEntered { break }
        _ = await recognizer.currentReadiness
        #expect(await whole.heard.count == 1, "the take's pass ran beside the piece")
        await whole.gate.release()
        #expect(try await heard.value.text == "hi")
        await encoder.release()

        #expect(try await finished.value == "hi", "the take's pass gave the final text")
        #expect(await whole.heard.count == 2)
        #expect(await whole.mostAtOnce == 1)
    }

    @Test(.timeLimit(.minutes(3))) func anUnusedHeadStartNeverRunsBesideTheReleasePass()
        async throws
    {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let encoder = Gate()
        let recognizer = try await streaming(whole, encoder: encoder, in: folder)

        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await recognizer.feed(spoken(seconds: 0.5))
        await recognizer.released()
        let entered = await eventually { await whole.gate.windows > 0 }
        try #require(entered, "the head start's window entered the engine")
        await recognizer.feed(spoken(seconds: 0.5))
        let finished = Task { try await recognizer.finish() }
        for await _ in encoder.firstEntered { break }
        _ = await recognizer.currentReadiness
        #expect(await whole.heard.count == 1, "the release pass ran beside the head start")
        await whole.gate.release()
        await encoder.release()

        #expect(try await finished.value == "hi")
        #expect(await whole.mostAtOnce == 1)
    }

    private func leftover(
        _ whole: ScriptedWhole, in folder: URL
    ) async throws -> UnifiedRecognizer {
        let encoder = Gate()
        await encoder.release()
        let recognizer = try await streaming(whole, encoder: encoder, in: folder)
        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await recognizer.feed(spoken(seconds: 1))
        _ = try await recognizer.finish()
        try #require(await whole.heard.count == 1, "the take's window is still in the engine")
        return recognizer
    }

    private func queued(_ recognizer: UnifiedRecognizer, behind whole: ScriptedWhole) async -> Bool
    {
        await eventually {
            let waiting = await recognizer.wholeRunsWaiting
            let ran = await whole.heard.count
            return waiting == 1 || ran > 1
        }
    }

    @Test(.timeLimit(.minutes(3))) func aPieceWaitsForATakesWindowStillInTheEngine() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = try await leftover(whole, in: folder)

        let heard = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let waits = await queued(recognizer, behind: whole)
        #expect(await whole.heard.count == 1, "the piece ran beside the take's window")
        await whole.gate.release()
        try #require(waits, "the piece waited for its turn")
        #expect(try await heard.value.text == "hi")
        #expect(await whole.mostAtOnce == 1)
    }

    @Test(.timeLimit(.minutes(3))) func aPieceQueuedBeforeATakeStartsRefusesWhenItsTurnComes()
        async throws
    {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = try await leftover(whole, in: folder)

        let heard = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let waits = await queued(recognizer, behind: whole)
        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await whole.gate.release()
        try #require(waits, "the piece waited for its turn")
        await #expect(throws: RecognitionError.alreadyRunning) { try await heard.value }
        #expect(await whole.heard.count == 1, "the piece ran while a take held the session")
        await recognizer.cancel()
    }

    @Test(.timeLimit(.minutes(3))) func aRollingStepOfAnEndedTakeNeverReachesTheEngine()
        async throws
    {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = try await leftover(whole, in: folder)
        await recognizer.setRollingPass(true)

        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await recognizer.feed(spoken(seconds: RollingPass.cutAfter + 0.5))
        let waits = await queued(recognizer, behind: whole)
        await recognizer.cancel()
        await whole.gate.release()
        try #require(waits, "the take's rolling step waited for its turn")
        #expect(try await recognizer.hear(piece: piece(seconds: 1)).text == "hi")
        #expect(await whole.heard.count == 2, "the ended take's rolling step ran")
    }

    @Test(.timeLimit(.minutes(3))) func anUnusedHeadStartGivesUpItsTurnsWhenFinishDecides()
        async throws
    {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let encoder = Gate()
        await encoder.release()
        let recognizer = try await streaming(whole, encoder: encoder, in: folder)
        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await recognizer.feed(spoken(seconds: RollingPass.window + 1))
        await recognizer.released()
        let entered = await eventually { await whole.gate.windows > 0 }
        try #require(entered, "the head start's first window entered the engine")
        await recognizer.feed(spoken(seconds: 0.5))

        let finished = Task { try await recognizer.finish() }
        let waits = await queued(recognizer, behind: whole)
        await whole.gate.release()
        try #require(waits, "the release pass waited for its turn")
        _ = try await finished.value
        #expect(await whole.heard.count == 3, "the unused head start's second window ran")
        #expect(await whole.mostAtOnce == 1)
    }

    @Test(.timeLimit(.minutes(3))) func aCancelledReleasePassGivesUpItsTurn() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)], holdsFirst: true)
        let recognizer = try await leftover(whole, in: folder)

        _ = try await recognizer.start(locale: Self.english, vocabulary: [])
        await recognizer.feed(spoken(seconds: 1))
        let finished = Task { try await recognizer.finish() }
        let waits = await queued(recognizer, behind: whole)
        await recognizer.cancel()
        await whole.gate.release()
        try #require(waits, "the release pass waited for its turn")
        _ = try? await finished.value
        #expect(try await recognizer.hear(piece: piece(seconds: 1)).text == "hi")
        #expect(await whole.heard.count == 2, "the cancelled release pass's window ran")
    }

    @Test func cancellationTakesPrecedenceOverAnEngineFailure() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let failure = RecognitionError.analyzerFailed("inference failed")
        let whole = ScriptedWhole(holdsFirst: true, failure: failure)
        let recognizer = await loaded(whole, in: folder)

        let first = Task { try await recognizer.hear(piece: piece(seconds: 1)) }
        let entered = await eventually { await whole.gate.windows > 0 }
        first.cancel()
        await whole.gate.release()
        let result = await first.result
        try #require(entered, "piece entered the engine")
        #expect(throws: CancellationError.self) { try result.get() }
        await #expect(throws: failure) {
            try await recognizer.hear(piece: piece(seconds: 1))
        }
    }

    @Test func aPieceLongerThanOneRunIsRefusedAndOneRunLongIsHeardUnpadded() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)])
        let recognizer = await loaded(whole, in: folder)
        let longest = RollingPass.windowSamples

        let tooLong = RecognitionError.pieceTooLong(
            seconds: Double(longest + 1) / SpeechAudio.sampleRate)
        await #expect(throws: tooLong) {
            try await recognizer.hear(piece: [Float](repeating: 0.1, count: longest + 1))
        }
        #expect(await whole.heard.isEmpty)

        _ = try await recognizer.hear(piece: [Float](repeating: 0.1, count: longest))
        #expect(await whole.heard == [longest])
    }

    @Test func anEmptyPieceIsHeardAsNothing() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = ScriptedWhole([token(" hi", 0.1, 0.2)])
        let recognizer = await loaded(whole, in: folder)

        #expect(try await recognizer.hear(piece: []) == HeardPiece(words: []))
        #expect(await whole.heard.isEmpty)
    }
}
