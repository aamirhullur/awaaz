import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct FormatConverterTests {
    private let sineRMS = 0.5 / Float(2).squareRoot()

    @Test func stereo48kBecomesMono16kFloat() throws {
        let source = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 48_000, amplitudes: [0.5, 0.5]))
        let converter = try FormatConverter(from: source.format)
        let output = try converter.convert(source)
        #expect(output.format.sampleRate == 16_000)
        #expect(output.format.channelCount == 1)
        #expect(output.format.commonFormat == .pcmFormatFloat32)
        #expect(output.frameLength > 14_000 && output.frameLength <= 16_032)
        #expect(abs(AudioLevel(measuring: output).rms - sineRMS) < 0.03)
        let tail = try converter.flush()
        #expect(abs(Int(output.frameLength + tail.frameLength) - 16_000) < 64)
    }

    @Test func int16VariantKeepsTheLevel() throws {
        let source = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 48_000, amplitudes: [0.5, 0.5]))
        let int16 = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false))
        let converter = try FormatConverter(from: source.format, to: int16)
        let output = try converter.convert(source)
        #expect(output.format.commonFormat == .pcmFormatInt16)
        #expect(output.format.sampleRate == 16_000)
        #expect(output.frameLength > 14_000 && output.frameLength <= 16_032)
        #expect(abs(Sine.rms(int16: output) - sineRMS) < 0.03)
    }

    // ADR 0003 D19
    @Test func aBufferAlreadyInTheTakesFormatIsUnchanged() throws {
        let chunk = try #require(Sine.buffer(sampleRate: 16_000, frames: 320, amplitudes: [0.5]))
        let converter = try FormatConverter(from: CaptureStream.format)
        var samples: [Float] = []
        for _ in 0..<10 { samples += try converter.convert(chunk).firstChannel }
        samples += try converter.flush().firstChannel
        #expect(samples == Array(repeating: chunk.firstChannel, count: 10).flatMap { $0 })
    }

    @Test func stateCarriesAcrossBuffers() throws {
        let chunk = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.5]))
        let converter = try FormatConverter(from: chunk.format)
        var total = 0
        for _ in 0..<10 {
            let output = try converter.convert(chunk)
            #expect(output.frameLength > 1_000 && output.frameLength < 2_000)
            total += Int(output.frameLength)
        }
        #expect(total > 15_000 && total <= 16_000)
        total += Int(try converter.flush().frameLength)
        #expect(abs(total - 16_000) < 64)
    }

    @Test func flushResetsForANewStream() throws {
        let chunk = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.5]))
        let converter = try FormatConverter(from: chunk.format)
        _ = try converter.convert(chunk)
        _ = try converter.flush()
        let again = try converter.convert(chunk)
        #expect(again.frameLength > 1_000)
        #expect(abs(AudioLevel(measuring: again).rms - sineRMS) < 0.03)
    }
}
