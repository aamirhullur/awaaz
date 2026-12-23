import AwaazAudio
import Foundation
import Testing

@testable import Awaaz

@Suite struct AudioPumpTests {
    @Test func aTakeWithoutARecordingStillKeepsItsSamples() async {
        let recognizer = FakeRecognizer(live: "")
        let pump = AudioPump(
            takeID: UUID(), recognizer: recognizer, audioURL: nil, pressedAt: .now
        ) { _ in }
        let (stream, input) = AsyncStream<CapturedBuffer>.makeStream()
        for buffer in ToneCapture.tone(seconds: 2) {
            input.yield(buffer)
        }
        input.finish()
        let audio = await pump.run(stream)
        #expect(audio.recording == nil)
        #expect(abs(audio.samples.count - 32_000) < 100)
        #expect(audio.samples.contains { abs($0) > 0.2 })
        #expect(recognizer.fed == 20)
    }

    // ADR 0002 D142
    @Test func aTakeTheRecognizerRefusedNeverReachesIt() async {
        let recognizer = FakeRecognizer(live: "")
        let pump = AudioPump(
            takeID: UUID(), recognizer: recognizer, audioURL: nil, pressedAt: .now
        ) { _ in }
        let (stream, input) = AsyncStream<CapturedBuffer>.makeStream()
        for buffer in ToneCapture.tone(seconds: 1) {
            input.yield(buffer)
        }
        input.finish()
        let audio = await pump.run(stream, after: Task { false })
        #expect(recognizer.fed == 0)
        #expect(abs(audio.samples.count - 16_000) < 100)
    }

    // ADR 0002 D142
    @Test func aCancelledTakeStopsFeedingTheRecognizer() async {
        let recognizer = FakeRecognizer(live: "")
        let pump = AudioPump(
            takeID: UUID(), recognizer: recognizer, audioURL: nil, pressedAt: .now
        ) { _ in }
        let (stream, input) = AsyncStream<CapturedBuffer>.makeStream()
        for buffer in ToneCapture.tone(seconds: 1) {
            input.yield(buffer)
        }
        input.finish()
        let (starting, start) = AsyncStream<Void>.makeStream()
        let ready = Task {
            for await _ in starting {}
            return true
        }
        let pumping = Task { await pump.run(stream, after: ready) }
        pumping.cancel()
        start.finish()
        _ = await pumping.value
        #expect(recognizer.fed == 0)
    }

    @Test func aTakeWithARecordingKeepsBoth() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-pump-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "take.m4a")
        let pump = AudioPump(
            takeID: UUID(), recognizer: FakeRecognizer(live: ""), audioURL: url,
            pressedAt: .now
        ) { _ in }
        let (stream, input) = AsyncStream<CapturedBuffer>.makeStream()
        for buffer in ToneCapture.tone(seconds: 1) {
            input.yield(buffer)
        }
        input.finish()
        let audio = await pump.run(stream)
        let recording = try #require(audio.recording)
        #expect(recording.url == url)
        #expect(abs(recording.duration - 1) < 0.05)
        #expect(abs(audio.samples.count - 16_000) < 100)
    }
}
