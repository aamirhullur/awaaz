import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

// ADR 0013 D206
actor FakeWhole: WholeTakeHearing {
    let gate = Gate()
    private(set) var calls = 0
    let returned: AsyncStream<Void>
    private let returning: AsyncStream<Void>.Continuation
    private let holdsFirst: Bool

    init(holdsFirst: Bool = false) {
        self.holdsFirst = holdsFirst
        (returned, returning) = AsyncStream<Void>.makeStream()
    }

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        calls += 1
        if holdsFirst { await gate.enter() }
        defer { returning.yield() }
        let word = (samples.max() ?? 0) > 0.25 ? " alpha" : " bravo"
        let seconds = Double(samples.count) / 16_000
        var timings: [TokenTiming] = []
        var start = 0.1
        while start + 0.2 <= seconds {
            timings.append(
                TokenTiming(
                    token: word, tokenId: 0, startTime: start, endTime: start + 0.2,
                    confidence: 1))
            start += 1
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: timings.map(\.token).joined(), tokenTimings: timings)
    }
}

private final class LiveLoads: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

// ADR 0002 D110
@Suite struct AbandonedFinishTests {
    private func audio(amplitude: Float, seconds: Double = 0.5) -> CapturedBuffer {
        let frames = AVAudioFrameCount(seconds * 16_000)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let channel = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            channel[frame] = amplitude * Float(sin(2 * Double.pi * 200 * Double(frame) / 16_000))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: 16_000),
            level: AudioLevel(measuring: buffer))
    }

    // ADR 0002 D111
    private func recognizer(
        encoder gate: Gate, whole: FakeWhole, loads: LiveLoads, in folder: URL,
        resets: Gate? = nil, failsFirst: Bool = false
    ) async throws -> UnifiedRecognizer {
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        let recognizer = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                loads.add()
                let encoder: any WindowEncoding =
                    failsFirst && loads.value == 1
                    ? FailingEncoder(gate: gate) : HeldEncoder(gate: gate)
                return try LiveUnifiedEngine(
                    config: latency.config, encoder: encoder, vocab: vocab,
                    onReset: resets.map { resets in { @Sendable in await resets.enter() } })
            },
            loadWhole: { @concurrent _ in whole })
        await recognizer.warmUp()
        return recognizer
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-abandoned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // ADR 0002 D112
    @Test func aCancelledFinishLeavesTheNextTakeAlone() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = Gate()
        let loads = LiveLoads()
        let whole = FakeWhole(holdsFirst: true)
        let recognizer = try await recognizer(
            encoder: gate, whole: whole, loads: loads, in: folder)
        #expect(await recognizer.currentReadiness == .ready)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3))
        let abandoned = Task { try await recognizer.finish() }
        for await _ in gate.firstEntered { break }
        await recognizer.cancel()

        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        let shown = Task {
            var texts: [String] = []
            for try await update in updates { texts.append(update.text) }
            return texts
        }
        await recognizer.feed(audio(amplitude: 0.2))
        await gate.release()
        await whole.gate.release()
        await #expect(throws: (any Error).self) { try await abandoned.value }

        #expect(try await recognizer.finish() == "bravo")
        #expect(try await shown.value.allSatisfy { !$0.contains("alpha") })
        #expect(loads.value == 1)
        #expect(await recognizer.currentReadiness == .ready)
    }

    // ADR 0002 D113
    @Test func audioFedDuringACancelIsDropped() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = Gate()
        let whole = FakeWhole()
        let recognizer = try await recognizer(
            encoder: gate, whole: whole, loads: LiveLoads(), in: folder)
        await recognizer.setRollingPass(true)

        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3, seconds: 3))
        for await _ in gate.firstEntered { break }
        let cancelling = Task { await recognizer.cancel() }
        // ADR 0002 D114
        for try await _ in updates {}
        await recognizer.feed(audio(amplitude: 0.3, seconds: 10))
        await gate.release()
        await cancelling.value

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
        #expect(await whole.calls == 1)
    }

    // ADR 0013 D207
    private func cancels(_ count: Int, in recognizer: UnifiedRecognizer) async -> Bool {
        for _ in 0..<10_000 {
            if await recognizer.cancelCalls >= count { return true }
            await Task.yield()
        }
        return false
    }

    // ADR 0002 D115
    @Test func aSecondCancelWaitsForTheFirstAndResetsNothing() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = Gate()
        let resets = Gate()
        await resets.release()
        let recognizer = try await recognizer(
            encoder: gate, whole: FakeWhole(), loads: LiveLoads(), in: folder, resets: resets)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3, seconds: 3))
        for await _ in gate.firstEntered { break }
        let first = Task { await recognizer.cancel() }
        try #require(await cancels(1, in: recognizer))
        let second = Task { await recognizer.cancel() }
        try #require(await cancels(2, in: recognizer))
        await gate.release()
        await second.value
        #expect(await resets.windows == 1)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await first.value
        #expect(await resets.windows == 1)
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
    }

    // ADR 0002 D116
    @Test func aCancelDuringTheFinishsResetLeavesTheNextTakeAlone() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = Gate()
        await gate.release()
        let resets = Gate()
        let recognizer = try await recognizer(
            encoder: gate, whole: FakeWhole(), loads: LiveLoads(), in: folder, resets: resets)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3))
        let finished = Task { try await recognizer.finish() }
        for await _ in resets.firstEntered { break }
        let cancelling = Task { await recognizer.cancel() }
        try #require(await cancels(1, in: recognizer))
        await resets.release()
        #expect(try await finished.value == "alpha")
        await cancelling.value
        #expect(await resets.windows == 1)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
        await recognizer.cancel()
        #expect(await resets.windows == 2)
    }

    // ADR 0002 D194
    @Test(arguments: [true, false])
    func aSlowLiveModelNeverHoldsBackTheAnswer(startsAtTheRelease: Bool) async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = Gate()
        let resets = Gate()
        await resets.release()
        let recognizer = try await recognizer(
            encoder: encoder, whole: FakeWhole(), loads: LiveLoads(), in: folder, resets: resets)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for _ in 0..<12 { await recognizer.feed(audio(amplitude: 0.3)) }
        for await _ in encoder.firstEntered { break }
        if startsAtTheRelease { await recognizer.released() }
        let finishing = Task<String?, Never> { try? await recognizer.finish() }
        let text = await UnifiedRecognizer.value(of: finishing, within: .seconds(20))
        #expect(text?.hasPrefix("alpha") == true, "the answer waited for the live model")
        #expect(await resets.windows == 0, "the live model is still at its first window")

        let next = Task {
            try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        }
        await encoder.release()
        _ = try await next.value
        #expect(await encoder.windows == 1, "the live model heard on for nobody")
        #expect(await resets.windows == 1)
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
    }

    // ADR 0002 D194
    @Test(arguments: [true, false])
    func aLiveModelThatFailsCostsNoWordsAndIsLoadedAgain(beforeTheAnswer: Bool) async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = Gate()
        let loads = LiveLoads()
        let whole = FakeWhole(holdsFirst: beforeTheAnswer)
        let recognizer = try await recognizer(
            encoder: encoder, whole: whole, loads: loads, in: folder, failsFirst: true)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3, seconds: 3))
        for await _ in encoder.firstEntered { break }
        let finishing = Task { try await recognizer.finish() }
        if beforeTheAnswer {
            for await _ in whole.gate.firstEntered { break }
            await encoder.release()
            for _ in 0..<1_000 { await Task.yield() }
            await whole.gate.release()
        }
        #expect(try await finishing.value.hasPrefix("alpha"))
        await encoder.release()
        await recognizer.untilPutAway()
        await recognizer.warmUp()
        #expect(loads.value == 2, "the broken engine is loaded again")

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
    }

    // ADR 0002 D117
    @Test func aCancelledTakesRollingPassLeavesTheNextTakeAlone() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = Gate()
        await encoder.release()
        let whole = FakeWhole(holdsFirst: true)
        let recognizer = try await recognizer(
            encoder: encoder, whole: whole, loads: LiveLoads(), in: folder)
        await recognizer.setRollingPass(true)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for _ in 0..<Int(RollingPass.cutAfter * 10) + 5 {
            await recognizer.feed(audio(amplitude: 0.3, seconds: 0.1))
        }
        for await _ in whole.gate.firstEntered { break }
        await recognizer.cancel()

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        await whole.gate.release()
        // ADR 0002 D118
        for await _ in whole.returned { break }
        _ = await recognizer.currentReadiness

        let text = try await recognizer.finish()
        #expect(text == "bravo")
    }
}
