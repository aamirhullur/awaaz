import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

/// A whole-take pass that hears a loud stretch as "alpha" and a quieter one as "bravo", one word
/// a second from 0.1 s, so a word of one take found in another shows where it came from. With
/// `holdsFirst` its first call waits for `gate`. `returned` gets one element as each call
/// returns.
actor FakeWhole: WholeTakeHearing {
    let gate = Gate()
    /// How many times the pass was asked to hear a stretch.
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

/// How many times the streaming models were loaded.
private final class LiveLoads: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

/// The real recognizer and engine together, on an encoder and a whole-take pass the test
/// holds: a take the app gives up on while work of it is still running, then the next take on
/// the same models, which must hear only its own audio.
@Suite struct AbandonedFinishTests {
    /// `seconds` at `amplitude` of a 200 Hz tone.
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

    /// A recognizer on `encoder` and `whole`, warmed up, with the folder the whole-take pass
    /// needs to be wanted; `loads` counts the streaming loads.
    private func recognizer(
        encoder gate: Gate, whole: FakeWhole, loads: LiveLoads, in folder: URL,
        resets: Gate? = nil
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
                return try LiveUnifiedEngine(
                    config: latency.config, encoder: HeldEncoder(gate: gate), vocab: vocab,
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

    /// The finish of a cancelled take, still in the encoder when the next take starts, ends
    /// without touching that take: the next take keeps its session and finishes on its own
    /// voiced audio through the whole finish, with none of the cancelled take's words in its
    /// text or its live words, and the models are not dropped and loaded again. Before, the
    /// stale finish ended the next take's session, so its finish failed and the press after an
    /// Escape during Finalizing showed Recognition failed.
    @Test func aCancelledFinishLeavesTheNextTakeAlone() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gate = Gate()
        let loads = LiveLoads()
        let recognizer = try await recognizer(
            encoder: gate, whole: FakeWhole(), loads: loads, in: folder)
        #expect(await recognizer.currentReadiness == .ready)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3))
        let abandoned = Task { try await recognizer.finish() }
        // The finish's last window is in the encoder, its whole-take pass heard "alpha".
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
        await #expect(throws: (any Error).self) { try await abandoned.value }

        #expect(try await recognizer.finish() == "bravo")
        #expect(try await shown.value.allSatisfy { !$0.contains("alpha") })
        #expect(loads.value == 1)
        #expect(await recognizer.currentReadiness == .ready)
    }

    /// Audio that arrives while a cancel waits for the take's fed work is dropped, and starts
    /// no rolling pass: before, it chained work the cancel neither cancelled nor waited for,
    /// which could put the cancelled take's audio into the models after their reset, under the
    /// next take, and ran a rolling pass over the cancelled take.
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
        // More than a first window's chunk and right context, so the fed work is in the encoder.
        await recognizer.feed(audio(amplitude: 0.3, seconds: 3))
        for await _ in gate.firstEntered { break }
        let cancelling = Task { await recognizer.cancel() }
        // The take's updates end as the cancel begins, before it waits for the fed work.
        for try await _ in updates {}
        // Past `RollingPass.cutAfter` with what came before, were it counted.
        await recognizer.feed(audio(amplitude: 0.3, seconds: 10))
        await gate.release()
        await cancelling.value

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        #expect(try await recognizer.finish() == "bravo")
        // The next take's whole-take pass alone: no rolling pass over the cancelled take.
        #expect(await whole.calls == 1)
    }

    /// Waits until `recognizer` has seen `count` cancels: each runs on the actor up to its first
    /// wait before this read can run there.
    private func cancels(_ count: Int, in recognizer: UnifiedRecognizer) async -> Bool {
        for _ in 0..<10_000 {
            if await recognizer.cancelCalls >= count { return true }
            await Task.yield()
        }
        return false
    }

    /// A second cancel of a take whose models are still being put away waits for that, as the
    /// first does, and never resets them again: the next take starts the moment either returns,
    /// on models reset once, and hears only its own audio.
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

    /// A cancel while a finished take's models are being reset waits for that reset and adds
    /// none: before, it reset them again, and the next take, started once the finish let the
    /// session go, could lose its audio to that second reset.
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
        // The finish's reset of the models is held.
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
        // The next take's own reset at its end.
        #expect(await resets.windows == 2)
    }

    /// A rolling pass of a cancelled take that lands after the next take started is dropped:
    /// before, it set the next take's commit to its own words, and the next take's whole-take
    /// pass pasted them as its own.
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
        // Past `RollingPass.cutAfter`, so the take starts its first pass.
        for _ in 0..<Int(RollingPass.cutAfter * 10) + 5 {
            await recognizer.feed(audio(amplitude: 0.3, seconds: 0.1))
        }
        for await _ in whole.gate.firstEntered { break }
        await recognizer.cancel()

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.2))
        await whole.gate.release()
        // The held pass has returned, and its absorb, queued on the recognizer before this
        // call, has run by the time the call comes back: the finish below reads the commit after.
        for await _ in whole.returned { break }
        _ = await recognizer.currentReadiness

        let text = try await recognizer.finish()
        #expect(text == "bravo")
    }
}
