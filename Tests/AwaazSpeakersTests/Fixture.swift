import AVFAudio
import CoreML
import Foundation
import Testing

enum Fixture {
    struct Turn: Equatable {
        let start: Double
        let end: Double
        let speaker: String
    }

    // ADR 0016 D13
    static let models = ProcessInfo.processInfo.environment["AWAAZ_SPEAKER_MODELS"].map {
        URL(filePath: $0)
    }

    // ADR 0016 D20
    static let hasNeuralEngine = MLComputeDevice.allComputeDevices.contains {
        if case .neuralEngine = $0 { true } else { false }
    }

    static func url(_ name: String) throws -> URL {
        try #require(
            Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    static func doubles(_ name: String) throws -> [Double] {
        let data = try Data(contentsOf: url(name))
        return data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
    }

    static func points(_ name: String) throws -> (count: Int, dimension: Int, values: [Double]) {
        let all = try doubles(name)
        return (Int(all[0]), Int(all[1]), Array(all.dropFirst(2)))
    }

    static func synth() throws -> [Float] {
        let file = try AVAudioFile(
            forReading: url("synth.flac"), commonFormat: .pcmFormatFloat32, interleaved: false)
        #expect(file.processingFormat.sampleRate == 16_000)
        #expect(file.processingFormat.channelCount == 1)
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    static func synthTurns() throws -> [Turn] {
        try String(contentsOf: url("synth.rttm"), encoding: .utf8).split(separator: "\n").map {
            let field = $0.split(separator: " ")
            let start = try #require(Double(field[3]))
            return Turn(
                start: start, end: start + (try #require(Double(field[4]))),
                speaker: String(field[7]))
        }
    }
}
