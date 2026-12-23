import AVFAudio
import AwaazRemote
import AwaazSpeech
import AwaazTestSupport
import CoreML
import Darwin
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazParakeet

private actor HeldWhole: WholeTakeHearing {
    private(set) var calls = 0
    private var held: CheckedContinuation<Void, Never>?
    private var released = false
    private let entered: AsyncStream<Void>.Continuation
    let firstEntered: AsyncStream<Void>
    private let returned: AsyncStream<Bool>.Continuation
    let firstReturnedCancelled: AsyncStream<Bool>

    init() {
        (firstEntered, entered) = AsyncStream<Void>.makeStream()
        (firstReturnedCancelled, returned) = AsyncStream<Bool>.makeStream()
    }

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        calls += 1
        if calls == 1, !released {
            entered.yield()
            await withCheckedContinuation { held = $0 }
            returned.yield(Task.isCancelled)
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(text: " alpha", tokenTimings: [])
    }

    func release() {
        released = true
        held?.resume()
        held = nil
    }
}

nonisolated private struct BrokenEncoder: WindowEncoding {
    struct Broken: Error {}

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        throw Broken()
    }
}

// ADR 0013 D320
@Suite struct FileFeedTests {
    private func unified(
        encoder: EncoderGate, whole: HeldWhole, in folder: URL
    ) async throws
        -> UnifiedRecognizer
    {
        try await unified(encoding: { GatedEncoder(gate: encoder) }, whole: whole, in: folder)
    }

    private func unified(
        encoding: @escaping @Sendable () -> any WindowEncoding, whole: HeldWhole, in folder: URL
    ) async throws
        -> UnifiedRecognizer
    {
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        let recognizer = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(config: latency.config, encoder: encoding(), vocab: vocab)
            },
            loadWhole: { @concurrent _ in whole })
        await recognizer.warmUp()
        return recognizer
    }

    @Test func aCancelStopsTheHearingWithinAWindowAndFreesTheRecognizer() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = EncoderGate()
        let whole = HeldWhole()
        let recognizer = try await unified(encoder: encoder, whole: whole, in: folder)
        let tone = try HotkeyTakeTests.toneFile(seconds: 60)
        let file = try HotkeyTakeTests.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }

        let hearing = Task {
            await FileFeed.hear(
                audio: file, with: recognizer, locale: HotkeyTakeTests.english, vocabulary: []
            ) { _ in }
        }
        for await _ in whole.firstEntered { break }
        for await _ in encoder.firstEntered { break }
        hearing.cancel()
        try #require(await eventually { await recognizer.cancelCalls >= 1 })
        await encoder.release()
        await whole.release()

        #expect(await hearing.value == .failure(.cancelled))
        let windows = await encoder.calls
        #expect(windows <= 2, "the minute fed at once is dropped, not heard")
        _ = try await recognizer.start(locale: HotkeyTakeTests.english, vocabulary: [])
        await recognizer.cancel()
    }

    private func brokenFile() throws -> URL {
        let tone = try HotkeyTakeTests.toneFile(seconds: 3)
        defer { try? FileManager.default.removeItem(at: tone) }
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString).caf")
        let input = try AVAudioFile(forReading: tone)
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length)))
        try input.read(into: buffer)
        do {
            let output = try AVAudioFile(forWriting: url, settings: input.processingFormat.settings)
            try output.write(from: buffer)
        }
        let data = try Data(contentsOf: url)
        try data.prefix(data.count / 2).write(to: url)
        return url
    }

    @Test func aFileThatBreaksPartWayIsUnsupportedAndFreesTheRecognizer() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = EncoderGate()
        await encoder.release()
        let recognizer = try await unified(encoder: encoder, whole: HeldWhole(), in: folder)
        let broken = try brokenFile()
        let opened = try AVAudioFile(forReading: broken)
        #expect(opened.length > 24_000, "the header claims more than the half the file holds")
        let file = try HotkeyTakeTests.opened(broken)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: broken)
        }
        let heard = await FileFeed.hear(
            audio: file, with: recognizer, locale: HotkeyTakeTests.english, vocabulary: []
        ) { _ in }
        #expect(heard == .failure(.unsupportedAudio))
        #expect(await recognizer.cancelCalls == 1)
        _ = try await recognizer.start(locale: HotkeyTakeTests.english, vocabulary: [])
        await recognizer.cancel()
    }

    @Test func aFileLongerThanTheLimitIsRefusedBeforeTheRecognizerStarts() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let recognizer = try await unified(encoder: EncoderGate(), whole: HeldWhole(), in: folder)
        let tone = try HotkeyTakeTests.toneFile(seconds: 2)
        let file = try HotkeyTakeTests.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let heard = await FileFeed.hear(
            audio: file, with: recognizer, locale: HotkeyTakeTests.english, vocabulary: [],
            longest: .seconds(1)
        ) { _ in }
        #expect(heard == .failure(.tooLong))
        #expect(await recognizer.cancelCalls == 0)
    }

    // ADR 0002 D194
    @Test func aFinishThatFailsStopsTheWholeTakePassItsTakeStarted() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = HeldWhole()
        let recognizer = try await unified(
            encoding: { BrokenEncoder() }, whole: whole, in: folder)
        let tone = try HotkeyTakeTests.toneFile(seconds: 5)
        defer { try? FileManager.default.removeItem(at: tone) }
        let samples = try FileFeed.samples(of: tone).map { $0 * 0.0355 }
        #expect(UnifiedRecognizer.voice(in: samples) == .unsure)
        _ = try await recognizer.start(locale: HotkeyTakeTests.english, vocabulary: [])
        for start in FileFeed.starts(in: samples) {
            await recognizer.feed(try #require(FileFeed.buffer(of: samples, from: start)))
        }
        await recognizer.released()
        for await _ in whole.firstEntered { break }
        await #expect(throws: RecognitionError.self) { try await recognizer.finish() }
        await whole.release()
        var cancelled = false
        for await seen in whole.firstReturnedCancelled {
            cancelled = seen
            break
        }
        #expect(cancelled, "the pass a failed finish leaves behind is cancelled")
    }

    @Test func aCancelDuringFinishStopsTheWholeTakePassTheFinishStarted() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let encoder = EncoderGate()
        await encoder.release()
        let whole = HeldWhole()
        let recognizer = try await unified(encoder: encoder, whole: whole, in: folder)
        let tone = try HotkeyTakeTests.toneFile(seconds: 5)
        defer { try? FileManager.default.removeItem(at: tone) }
        let samples = try FileFeed.samples(of: tone)
        _ = try await recognizer.start(locale: HotkeyTakeTests.english, vocabulary: [])
        for start in FileFeed.starts(in: samples) {
            await recognizer.feed(try #require(FileFeed.buffer(of: samples, from: start)))
        }
        let finishing = Task { try await recognizer.finish() }
        for await _ in whole.firstEntered { break }
        await recognizer.cancel()
        await whole.release()
        var cancelled = false
        for await seen in whole.firstReturnedCancelled {
            cancelled = seen
            break
        }
        #expect(cancelled, "the pass the finish started is cancelled with its take")
        _ = await finishing.result
    }

    @Test func aLocaleTheRecognizerCannotHearIsNamedAsSuch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-file-feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let recognizer = try await unified(encoder: EncoderGate(), whole: HeldWhole(), in: folder)
        let tone = try HotkeyTakeTests.toneFile(seconds: 1)
        let file = try HotkeyTakeTests.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let heard = await FileFeed.hear(
            audio: file, with: recognizer, locale: Locale(identifier: "fr_FR"), vocabulary: []
        ) { _ in }
        #expect(heard == .failure(.unsupportedLocale))
    }
}
