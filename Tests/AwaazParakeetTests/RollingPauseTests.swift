import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazSpeech
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazParakeet

// ADR 0002 D195
struct CountedTake {
    static let rate = 16_000
    static let wordSamples = 4_800

    let samples: [Float]
    let text: String

    init(starts: [Double], seconds: Double) {
        var samples = (0..<Int(seconds * Double(Self.rate))).map { Float($0 + 1) * -1e-10 }
        for (index, start) in starts.enumerated() {
            let first = Int(start * Double(Self.rate))
            for at in first..<(first + Self.wordSamples) { samples[at] = Self.level(index) }
        }
        self.samples = samples
        text = starts.indices.map(Self.name).joined(separator: " ")
    }

    static func level(_ index: Int) -> Float { 0.1 + Float(index) * 1e-4 }

    // ADR 0002 D125
    static func name(_ index: Int) -> String {
        var letters = ""
        var rest = index
        repeat {
            letters.append(Character(UnicodeScalar(UInt8(97 + rest % 26))))
            rest /= 26
        } while rest > 0
        return "b" + letters
    }

    static func place(of window: [Float]) -> Int? {
        window.firstIndex { $0 < 0 }.map { Int((Double(window[$0]) * -1e10).rounded()) - 1 - $0 }
    }

    // ADR 0002 D126
    static func tokens(in window: [Float]) -> [TokenTiming] {
        var tokens: [TokenTiming] = []
        var at = 0
        while at < window.count {
            guard window[at] > 0 else {
                at += 1
                continue
            }
            let first = at
            while at < window.count, window[at] == window[first] { at += 1 }
            guard at - first == wordSamples else { continue }
            let index = Int(((window[first] - 0.1) * 1e4).rounded())
            tokens.append(
                TokenTiming(
                    token: " " + name(index), tokenId: 0,
                    startTime: Double(first) / Double(rate), endTime: Double(at) / Double(rate),
                    confidence: 1))
        }
        return tokens
    }
}

actor CountingWhole: WholeTakeHearing {
    private(set) var windows: [Range<Int>] = []

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        if let first = CountedTake.place(of: samples) {
            windows.append(first..<(first + samples.count))
        }
        let tokens = CountedTake.tokens(in: samples)
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: tokens.map(\.token).joined(), tokenTimings: tokens)
    }
}

// ADR 0002 D195
@Suite struct RollingPauseTests {
    struct Talk: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let starts: [Double]
        let seconds: Double

        init(_ description: String, _ parts: [(from: Double, to: Double)], seconds: Double) {
            testDescription = description
            starts = parts.flatMap { Self.words(from: $0.from, to: $0.to) }
            self.seconds = seconds
        }

        static func words(from: Double, to: Double) -> [Double] {
            var starts: [Double] = []
            var at = from
            while at < to {
                starts.append(at)
                at += starts.count % 8 == 0 ? 0.9 : 0.5
            }
            return starts
        }
    }

    static let talks = [
        Talk("no pause", [(0.2, 60)], seconds: 60.6),
        Talk("a short pause", [(0.2, 6), (14, 50)], seconds: 50.6),
        Talk("a pause as long as a window", [(0.2, 6), (21, 60)], seconds: 60.6),
        Talk("a long pause", [(0.2, 20), (60, 100)], seconds: 100.6),
        Talk("two long pauses", [(0.2, 9), (30, 50), (75, 90)], seconds: 90.6),
        Talk("one word, then a long pause", [(1, 1.4), (40, 60)], seconds: 60.6),
        Talk("a long quiet start", [(33, 70)], seconds: 70.6),
        Talk("a long quiet end", [(0.2, 9)], seconds: 70),
    ]

    private static func buffer(_ part: ArraySlice<Float>) throws -> CapturedBuffer {
        let pcm = try #require(
            AVAudioPCMBuffer(
                pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(part.count)))
        pcm.frameLength = AVAudioFrameCount(part.count)
        let channel = try #require(pcm.floatChannelData)[0]
        for (offset, sample) in part.enumerated() { channel[offset] = sample }
        return CapturedBuffer(
            buffer: pcm,
            time: AVAudioTime(
                sampleTime: AVAudioFramePosition(part.startIndex), atRate: SpeechAudio.sampleRate),
            level: AudioLevel(measuring: pcm))
    }

    @Test(arguments: talks)
    func aPauseNeverStopsTheRollingPass(_ talk: Talk) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-pause-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = CountingWhole()
        let recognizer = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in LiveUnifiedEngine(config: latency.config) },
            loadWhole: { @concurrent _ in whole })
        await recognizer.warmUp()
        await recognizer.setRollingPass(true)

        let take = CountedTake(starts: talk.starts, seconds: talk.seconds)
        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        for first in stride(from: 0, to: take.samples.count, by: 1_600) {
            await recognizer.feed(
                try Self.buffer(take.samples[first..<min(first + 1_600, take.samples.count)]))
            try #require(await eventually { await !recognizer.isRolling })
        }
        let before = await whole.windows
        await recognizer.released()
        let text = try await recognizer.finish()
        let windows = await whole.windows

        #expect(text == take.text)
        #expect(Set(windows).count == windows.count, "the same audio was heard again")
        #expect(windows.allSatisfy { $0.count <= RollingPass.windowSamples })
        #expect(windows.count - before.count <= 2, "the release heard what a pause left")
    }
}
