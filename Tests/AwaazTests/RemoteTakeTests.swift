import AVFAudio
import AwaazRemote
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

extension HotkeyTakeTests {
    static let english = Locale(identifier: "en_US")

    static func toneFile(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-remote-take-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let channel = try #require(buffer.floatChannelData?[0])
        for frame in 0..<Int(frames) {
            channel[frame] = 0.3 * sin(Float(frame) * 2 * .pi * 440 / Float(format.sampleRate))
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    @Test func aPressDuringARemoteRequestCancelsItAndTheTakeGoesAhead() async throws {
        let file = try Self.toneFile(seconds: 1)
        defer { try? FileManager.default.removeItem(at: file) }
        let recognizer = FakeRecognizer(
            takes: ["from the file", "hello there"], finishHangs: true, slowFinishes: 1)
        try await withRig(recognizer: recognizer) { rig in
            let remote = Task {
                await rig.coordinator.hear(file: file, locale: Self.english, shaped: false) { _ in }
            }
            #expect(
                await eventually {
                    rig.coordinator.recognizerHolder == .remote && rig.recognizer.fed >= 50
                })
            rig.key.press(at: 0)
            #expect(await remote.value == .failure(.cancelled))
            rig.key.release(at: 1)
            #expect(await eventually { rig.storedTakes() == 1 })
            let stored = try rig.store.takes(limit: 1)
            #expect(stored.first?.rawText == "hello there")
            #expect(rig.recognizer.violations.isEmpty)
            #expect(await eventually { rig.coordinator.recognizerHolder == .nobody })
        }
    }

    @Test func aRemoteRequestDuringATakeIsBusyAtOnce() async throws {
        let file = try Self.toneFile(seconds: 1)
        defer { try? FileManager.default.removeItem(at: file) }
        try await withRig { rig in
            rig.key.press(at: 0)
            #expect(
                await eventually {
                    rig.coordinator.recognizerHolder == .takes && rig.recognizer.fed >= 5
                })
            let heard = await rig.coordinator.hear(file: file, locale: Self.english, shaped: true) {
                _ in
            }
            #expect(heard == .failure(.busy))
            rig.key.release(at: 1)
            #expect(await eventually { rig.storedTakes() == 1 })
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    @Test func aRemoteRequestShapesLikeATakeAndLeavesNoTrace() async throws {
        let file = try Self.toneFile(seconds: 1)
        defer { try? FileManager.default.removeItem(at: file) }
        try await withRig { rig in
            rig.vocabulary.store = rig.store
            rig.vocabulary.setReplacement(spoken: "hello there", written: "General Kenobi")
            let shaped = try await rig.coordinator.hear(
                file: file, locale: Self.english, shaped: true
            ) { _ in }.get()
            #expect(shaped.text.contains("General Kenobi"))
            #expect(shaped.duration == .seconds(1))
            let raw = try await rig.coordinator.hear(
                file: file, locale: Self.english, shaped: false
            ) { _ in }.get()
            #expect(raw.text == "hello there")
            #expect(rig.storedTakes() == 0)
            #expect(!rig.preview.isShown)
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    @Test func aRemoteRequestNamesAFileItCannotHear() async throws {
        let text = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-remote-take-\(UUID().uuidString).wav")
        try Data("not audio".utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        try await withRig { rig in
            let missing = URL(filePath: "/nonexistent/awaaz-remote.wav")
            #expect(
                await rig.coordinator.hear(file: missing, locale: Self.english, shaped: true) {
                    _ in
                } == .failure(.fileUnreadable))
            #expect(
                await rig.coordinator.hear(file: text, locale: Self.english, shaped: true) {
                    _ in
                } == .failure(.unsupportedAudio))
        }
    }
}
