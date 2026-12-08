import AVFAudio
import Foundation
import Testing

@testable import AwaazParakeet

// ADR 0002 D189
@Suite(.enabled(if: CallSoak.isEnabled), .timeLimit(.minutes(10)))
nonisolated struct LiveStreamsTests {
    static let seconds = 30
    static let piece = 5_120

    private func buffer(_ samples: ArraySlice<Float>) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let pcm = AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        pcm.frameLength = AVAudioFrameCount(samples.count)
        let channel = pcm.floatChannelData![0]
        for (offset, sample) in samples.enumerated() { channel[offset] = sample }
        return pcm
    }

    @Test func tracksHeardInTurnOnOneEngineGiveEachTheTextItGivesAlone() async throws {
        let call = try CallSoak.call.get()
        let models = try #require(CallSoak.models)
        let length = Self.seconds * 16_000
        try #require(call.count >= 3 * length)
        let slices = (0..<3).map { call[($0 * length)..<(($0 + 1) * length)] }
        let engine = LiveUnifiedEngine(config: UnifiedLatency.standard.config)
        try await engine.loadModels(from: await ModelHome.settled(models))

        var alone: [String] = []
        for slice in slices {
            for start in stride(from: slice.startIndex, to: slice.endIndex, by: Self.piece) {
                try await engine.appendAudio(
                    buffer(slice[start..<min(start + Self.piece, slice.endIndex)]))
                try await engine.processBufferedAudio()
            }
            alone.append(try await engine.finish())
            try await engine.reset()
        }

        let streams: [LiveStream] = [.preview(track: 0), .preview(track: 1), .take]
        for offset in stride(from: 0, to: length, by: Self.piece) {
            for (stream, slice) in zip(streams, slices) {
                let start = slice.startIndex + offset
                try await engine.appendAudio(
                    buffer(slice[start..<min(start + Self.piece, slice.endIndex)]), to: stream)
                try await engine.processBufferedAudio(of: stream)
            }
        }
        var together: [String] = []
        for stream in streams { together.append(try await engine.finish(of: stream)) }

        #expect(alone.allSatisfy { $0.split(separator: " ").count > 20 })
        #expect(together == alone)
    }
}
