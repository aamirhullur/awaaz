import AVFAudio
import Foundation
import Testing

@testable import AwaazAudio

@Suite struct TakeRecorderTests {
    private let url = FileManager.default.temporaryDirectory.appending(
        path: "awaaz-recorder-\(UUID().uuidString).m4a")

    @Test func twoSecondsLandUnderTwentyKilobytes() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let chunk = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3, 0.3]))
        var recorder = try TakeRecorder(url: url, sourceFormat: chunk.format)
        for _ in 0..<20 {
            try recorder.append(chunk)
        }
        try recorder.finish()
        #expect(abs(recorder.duration - 2) < 0.01)

        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.sampleRate == 16_000)
        #expect(file.fileFormat.channelCount == 1)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        #expect(abs(duration - 2) < 0.15)
        let size = try #require(
            FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(size < 20_000)
        #expect(size > 4_000)
    }

    @Test func finishedRecorderRefusesMore() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let chunk = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3]))
        var recorder = try TakeRecorder(url: url, sourceFormat: chunk.format)
        try recorder.append(chunk)
        try recorder.finish()
        #expect(throws: RecordingError.finished(url)) { try recorder.finish() }
        #expect(throws: RecordingError.finished(url)) { try recorder.append(chunk) }
    }

    @Test func longTakeOutgrowsTheHeaderReservation() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let chunk = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3]))
        var recorder = try TakeRecorder(url: url, sourceFormat: chunk.format)
        let seconds = Int(TakeRecorder.reservedSeconds) + 60
        for _ in 0..<(10 * seconds) {
            try recorder.append(chunk)
        }
        try recorder.finish()
        #expect(abs(recorder.duration - Double(seconds)) < 0.05)
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        #expect(abs(duration - Double(seconds)) < 0.15)
    }

    @Test func unwritableLocationFails() throws {
        let chunk = try #require(Sine.buffer(sampleRate: 48_000, frames: 480, amplitudes: [0.3]))
        let bad = URL(filePath: "/nonexistent-awaaz-dir/take.m4a")
        #expect(throws: RecordingError.self) {
            try TakeRecorder(url: bad, sourceFormat: chunk.format)
        }
    }
}
