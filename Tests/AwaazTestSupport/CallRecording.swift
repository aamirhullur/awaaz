import AVFAudio
import Foundation

public enum CallRecording {
    public struct Turn: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let speaker: String
    }

    // ADR 0016 D19
    public static let folder = ProcessInfo.processInfo.environment["AWAAZ_CALL_AUDIO"].map {
        URL(filePath: $0)
    }

    public static let sampleRate = 16_000.0

    public static func samples(in folder: URL) throws -> [Float] {
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "wav" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.flatMap(mono)
    }

    public static func reference(beside folder: URL, until end: Double) throws -> [Turn] {
        let text = try String(
            contentsOf: folder.deletingLastPathComponent().appending(
                path: "transcript-speakers.md"),
            encoding: .utf8)
        let marks = text.matches(
            of: /^\[(\d+):(\d+)\] \*\*(Speaker \d+):\*\*/.anchorsMatchLineEndings()
        )
        .compactMap { match -> (start: Double, speaker: String)? in
            guard let minutes = Double(match.1), let seconds = Double(match.2) else {
                return nil
            }
            return (minutes * 60 + seconds, String(match.3))
        }
        return marks.enumerated().map { index, mark in
            Turn(
                start: mark.start,
                end: index + 1 < marks.count ? marks[index + 1].start : end,
                speaker: mark.speaker)
        }
    }

    private static func mono(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard
            let target = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1,
                interleaved: false),
            let converter = AVAudioConverter(from: file.processingFormat, to: target),
            let input = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
            let output = AVAudioPCMBuffer(
                pcmFormat: target,
                frameCapacity: AVAudioFrameCount(
                    Double(file.length) * sampleRate / file.processingFormat.sampleRate) + 1024)
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: input)
        converter.downmix = true
        var given = false
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { _, state in
            if given {
                state.pointee = .endOfStream
                return nil
            }
            given = true
            state.pointee = .haveData
            return input
        }
        if let failure { throw failure }
        guard status != .error, let channel = output.floatChannelData?[0] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
