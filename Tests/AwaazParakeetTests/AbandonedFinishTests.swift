import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

/// The real recognizer and engine together, on an encoder the test holds: a take the app gives
/// up on while its finish is in the encoder, then the next take on the same models.
@Suite struct AbandonedFinishTests {
    private struct Failed: Error {}

    /// Half a second at `amplitude` of a 200 Hz tone.
    private func audio(amplitude: Float) -> CapturedBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_000)!
        buffer.frameLength = 8_000
        let channel = buffer.floatChannelData![0]
        for frame in 0..<8_000 {
            channel[frame] = amplitude * Float(sin(2 * Double.pi * 200 * Double(frame) / 16_000))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: 16_000),
            level: AudioLevel(measuring: buffer))
    }

    /// The finish of a cancelled take, still in the encoder when the next take starts, ends
    /// without touching that take: the next take keeps its session and finishes on its own
    /// audio, and the models are not dropped and loaded again. Before, the stale finish ended
    /// the next take's session, so its finish failed and the press after an Escape during
    /// Finalizing showed Recognition failed.
    @Test func aCancelledFinishLeavesTheNextTakeAlone() async throws {
        let gate = Gate()
        let vocab = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-vocab-\(UUID().uuidString).json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        defer { try? FileManager.default.removeItem(at: vocab) }
        let loads = Mutex(0)
        let recognizer = UnifiedRecognizer(
            modelsDirectory: FileManager.default.temporaryDirectory,
            loadLive: { @concurrent _, latency in
                loads.withLock { $0 += 1 }
                return try LiveUnifiedEngine(
                    config: latency.config, encoder: HeldEncoder(gate: gate), vocab: vocab)
            },
            loadWhole: { @concurrent _ in throw Failed() })
        await recognizer.warmUp()
        #expect(await recognizer.currentReadiness == .ready)

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0.3))
        let abandoned = Task { try await recognizer.finish() }
        // The finish's last window is in the encoder.
        for await _ in gate.firstEntered { break }
        await recognizer.cancel()

        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(audio(amplitude: 0))
        await gate.release()
        await #expect(throws: (any Error).self) { try await abandoned.value }

        #expect(try await recognizer.finish() == "")
        #expect(loads.withLock { $0 } == 1)
        #expect(await recognizer.currentReadiness == .ready)
    }
}
