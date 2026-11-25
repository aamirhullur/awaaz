import AVFAudio
import AwaazAudio
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

private final class Loads: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

@Suite struct UnifiedRecognizerLoadTests {
    private struct Failed: Error {}

    // ADR 0002 D127
    private static func unloaded(loads: Loads) -> UnifiedRecognizer.LiveLoad {
        { @concurrent _, latency in
            loads.add()
            return LiveUnifiedEngine(config: latency.config)
        }
    }

    // ADR 0002 D128
    private func voice() -> CapturedBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_000)!
        buffer.frameLength = 8_000
        let channel = buffer.floatChannelData![0]
        for frame in 0..<8_000 {
            channel[frame] = 0.3 * Float(sin(2 * Double.pi * 200 * Double(frame) / 16_000))
        }
        return CapturedBuffer(
            buffer: buffer, time: AVAudioTime(sampleTime: 0, atRate: 16_000),
            level: AudioLevel(measuring: buffer))
    }


    // ADR 0002 D129
    @Test func aFailedTakeLoadsTheModelsAgain() async throws {
        let loads = Loads()
        let recognizer = UnifiedRecognizer(
            modelsDirectory: FileManager.default.temporaryDirectory,
            loadLive: Self.unloaded(loads: loads), loadWhole: { @concurrent _ in throw Failed() })
        await recognizer.warmUp()
        #expect(await recognizer.currentReadiness == .ready)
        _ = try await recognizer.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        await recognizer.feed(voice())
        do {
            _ = try await recognizer.finish()
            Issue.record("a take on engines without models finished")
        } catch {}
        #expect(await eventually { await recognizer.currentReadiness == .ready })
        #expect(loads.value == 2)
    }

    // ADR 0002 D130
    @Test func aFailedWholeTakeLoadIsTriedAgain() async throws {
        let models = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: models) }
        let encoder = models.appending(
            path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8))
        try FileManager.default.createDirectory(at: encoder, withIntermediateDirectories: true)
        let wholeLoads = Loads()
        let recognizer = UnifiedRecognizer(
            modelsDirectory: models, loadLive: Self.unloaded(loads: Loads()),
            loadWhole: { @concurrent _ in
                wholeLoads.add()
                throw Failed()
            })
        await recognizer.warmUp()
        #expect(wholeLoads.value == 1)
        #expect(
            await eventually {
                await recognizer.setWholeTake(true)
                return wholeLoads.value == 2
            })
    }
}
