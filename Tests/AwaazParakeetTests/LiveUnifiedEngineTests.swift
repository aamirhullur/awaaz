import AVFAudio
@preconcurrency import CoreML
import Foundation
import Testing

@testable import AwaazParakeet

actor Gate {
    private(set) var windows = 0
    private var held: CheckedContinuation<Void, Never>?
    private var released = false
    private let entered: AsyncStream<Void>.Continuation
    let firstEntered: AsyncStream<Void>

    init() {
        (firstEntered, entered) = AsyncStream<Void>.makeStream()
    }

    func enter() async {
        windows += 1
        guard windows == 1, !released else { return }
        entered.yield()
        await withCheckedContinuation { held = $0 }
    }

    func release() {
        released = true
        held?.resume()
        held = nil
    }
}

final class HeldEncoder: WindowEncoding {
    let gate: Gate

    init(gate: Gate) {
        self.gate = gate
    }

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        await gate.enter()
        let encoded = try MLMultiArray(shape: [1, 1, 8], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 8
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

@Suite struct LiveUnifiedEngineTests {
    private func tone(seconds: Double) -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(seconds * 16_000)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let channel = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            channel[frame] = 0.3 * Float(sin(2 * Double.pi * 200 * Double(frame) / 16_000))
        }
        return buffer
    }

    private func vocab() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-vocab-\(UUID().uuidString).json")
        try Data(#"{"0": "a"}"#.utf8).write(to: url)
        return url
    }

    // ADR 0002 D119
    @Test func aResetUnderAFinishLeavesTheNextTakeAlone() async throws {
        let gate = Gate()
        let vocab = try vocab()
        defer { try? FileManager.default.removeItem(at: vocab) }
        let engine = try LiveUnifiedEngine(
            config: UnifiedConfig(), encoder: HeldEncoder(gate: gate), vocab: vocab)
        try await engine.appendAudio(tone(seconds: 0.5))
        let abandoned = Task { try await engine.finish() }
        for await _ in gate.firstEntered { break }

        try await engine.reset()
        // ADR 0002 D120
        try await engine.appendAudio(tone(seconds: 3))
        await gate.release()

        await #expect(throws: CancellationError.self) { try await abandoned.value }
        #expect(await gate.windows == 1)
        try await engine.processBufferedAudio()
        #expect(await gate.windows == 2)
    }
}
