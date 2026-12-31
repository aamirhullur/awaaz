import AVFAudio
import AwaazRemote
import AwaazStore
import AwaazTestSupport
import Darwin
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

    static func opened(_ file: URL) throws -> Int32 {
        let fd = open(file.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        try #require(fd >= 0)
        return fd
    }

    @Test func aPressDuringARemoteRequestCancelsItAndTheTakeGoesAhead() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file", "hello there"], finishHangs: true, slowFinishes: 1)
        try await withRig(recognizer: recognizer) { rig in
            let remote = Task {
                await rig.coordinator.hear(audio: file, locale: Self.english, shaped: false) { _ in
                }
            }
            #expect(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote && rig.recognizer.fed >= 50
                })
            rig.key.press(at: 0)
            #expect(await remote.value == .failure(.cancelled))
            rig.key.release(at: 1)
            #expect(await eventually { rig.storedTakes() == 1 })
            let stored = try rig.store.takes(limit: 1)
            #expect(stored.first?.rawText == "hello there")
            #expect(rig.recognizer.violations.isEmpty)
            #expect(await eventually { rig.coordinator.line.recognizerHolder == .nobody })
        }
    }

    // ADR 0001 D75
    @Test
    func aCancelledRemoteRequestIsAnsweredWhileItsRecognizerIsStuck() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file"], finishHangs: true, holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            let answer = Answered()
            let remote = Task {
                answer.value = await rig.coordinator.hear(
                    audio: file, locale: Self.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote && rig.recognizer.fed >= 50
                })
            remote.cancel()
            let answered = await eventually { answer.value != nil }
            let stuck = await eventually { rig.recognizer.cancelsWaiting == 1 }
            rig.recognizer.endSlowFinishes()
            #expect(answered, "the client hears its request was cancelled, not silence")
            #expect(stuck, "the recognizer was still putting the request away")
            #expect(answer.value == .failure(.cancelled))
            #expect(await eventually { rig.coordinator.line.recognizerHolder == .nobody })
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D75
    @Test
    func aRequestCancelledInLineNeverTouchesItsFile() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let first = try Self.opened(tone)
        let second = try Self.opened(tone)
        defer {
            close(first)
            close(second)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["hello there", "from the file"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            rig.key.press(at: 0)
            try #require(await eventually { recognizer.sessionsStarted == 1 })
            rig.key.release(at: 1)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                    recognizer.cancelsWaiting == 1
                        && rig.coordinator.line.recognizerHolder == .nobody
                }, "the take ended and the recognizer has not put it away")
            let waiting = Task {
                await rig.coordinator.hear(audio: second, locale: Self.english, shaped: false) {
                    _ in
                }
            }
            try #require(await eventually { rig.coordinator.line.recognizerHolder == .remote })
            waiting.cancel()
            #expect(await waiting.value == .failure(.cancelled))
            var start = [UInt8](repeating: 0, count: 4)
            try #require(read(second, &start, 4) == 4)
            recognizer.endCancels()
            let next = Answered()
            #expect(
                await eventually {
                    next.value = await rig.coordinator.hear(
                        audio: first, locale: Self.english, shaped: false
                    ) { _ in }
                    return next.value != .failure(.busy)
                }, "a request after the line moved on is heard")
            #expect(
                next.value == .success(FileFeed.Heard(text: "from the file", duration: .seconds(1)))
            )
            #expect(
                lseek(second, 0, SEEK_CUR) == 4,
                "the request cancelled in line moved its client's file after it was answered")
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D75
    @Test
    func aRequestWhileACancelledOneIsPutAwayIsBusy() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let first = try Self.opened(tone)
        let second = try Self.opened(tone)
        defer {
            close(first)
            close(second)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file", "from the next file"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            let held = Task {
                await rig.coordinator.hear(audio: first, locale: Self.english, shaped: false) {
                    _ in
                }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote && rig.recognizer.fed >= 50
                })
            held.cancel()
            #expect(await held.value == .failure(.cancelled))
            try #require(await eventually { recognizer.cancelsWaiting == 1 })
            let during = Answered()
            Task {
                during.value = await rig.coordinator.hear(
                    audio: second, locale: Self.english, shaped: false
                ) { _ in }
            }
            let answered = await eventually { during.value != nil }
            let refused = !rig.coordinator.line.acceptsRemoteRequest
            let free = rig.coordinator.line.recognizerHolder == .nobody
            recognizer.endCancels()
            #expect(refused, "awaaz status says busy while the cancelled request is put away")
            #expect(free, "nothing holds the recognizer, so a meeting's piece is not held up")
            #expect(answered, "a request behind a cancelled one still being put away hears at once")
            #expect(during.value == .failure(.busy))
            let next = Answered()
            #expect(
                await eventually {
                    next.value = await rig.coordinator.hear(
                        audio: second, locale: Self.english, shaped: false
                    ) { _ in }
                    return next.value != .failure(.busy)
                }, "a request after the put-away ended is heard")
            #expect(
                next.value
                    == .success(FileFeed.Heard(text: "from the next file", duration: .seconds(1))))
            #expect(recognizer.violations.isEmpty)
        }
    }

    @Test func aRemoteRequestDuringATakeIsBusyAtOnce() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        try await withRig { rig in
            rig.key.press(at: 0)
            #expect(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .takes && rig.recognizer.fed >= 5
                })
            let heard = await rig.coordinator.hear(audio: file, locale: Self.english, shaped: true)
            {
                _ in
            }
            #expect(heard == .failure(.busy))
            rig.key.release(at: 1)
            #expect(await eventually { rig.storedTakes() == 1 })
            #expect(rig.recognizer.violations.isEmpty)
        }
    }

    @Test func aRemoteRequestShapesLikeATakeAndLeavesNoTrace() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        try await withRig { rig in
            rig.vocabulary.store = rig.store
            rig.vocabulary.apply([.setReplacement(spoken: "hello there", written: "General Kenobi")]
            )
            let shaped = try await rig.coordinator.hear(
                audio: file, locale: Self.english, shaped: true
            ) { _ in }.get()
            #expect(shaped.text.contains("General Kenobi"))
            #expect(shaped.duration == .seconds(1))
            let raw = try await rig.coordinator.hear(
                audio: file, locale: Self.english, shaped: false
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
        let file = try Self.opened(text)
        var ends: [Int32] = [0, 0]
        try #require(pipe(&ends) == 0)
        defer {
            close(file)
            close(ends[0])
            close(ends[1])
            try? FileManager.default.removeItem(at: text)
        }
        try await withRig { rig in
            for (audio, failure) in [
                (file, TranscribeFailure.unsupportedAudio), (ends[0], .unsupportedAudio),
                (-1, .fileUnreadable),
            ] {
                #expect(
                    await rig.coordinator.hear(audio: audio, locale: Self.english, shaped: true) {
                        _ in
                    } == .failure(failure))
            }
        }
    }

    @Test func aRemoteRequestNeverExpandsASnippetThatATakeExpands() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        try await withRig { rig in
            rig.vocabulary.store = rig.store
            rig.vocabulary.apply([.setSnippet(trigger: "hello there", text: "my secret address")])
            let remote = try await rig.coordinator.hear(
                audio: file, locale: Self.english, shaped: true
            ) { _ in }.get()
            #expect(!remote.text.contains("secret"))
            #expect(remote.text.lowercased().contains("hello there"))
            rig.key.press(at: 0)
            #expect(await eventually { rig.recognizer.fed >= 5 })
            rig.key.release(at: 1)
            #expect(await eventually { rig.storedTakes() == 1 })
            let stored = try rig.store.takes(limit: 1)
            #expect(stored.first?.finalText.contains("my secret address") == true)
        }
    }

    // ADR 0001 D77
    @Test
    func aLongFileFinishingPastTheTakesMarginIsHeard() async throws {
        let tone = try Self.toneFile(seconds: 30)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the long file"], finishHangs: true, slowFinishes: 1)
        try await withRig(recognizer: recognizer) { rig in
            let answer = Answered()
            Task {
                answer.value = await rig.coordinator.hear(
                    audio: file, locale: Self.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote
                        && recognizer.finishesWaiting == 1
                }, "the whole file is fed and the recognizer is slow to finish it")
            // ADR 0013 D411
            let due = rig.clock.now.advanced(by: .seconds(30) + TakeCoordinator.stuckAfter)
            try #require(
                await eventually { rig.clock.deadlines.contains(due) },
                "the margin runs the file's 30 s and the take's own: \(rig.clock.pending)")
            await rig.clock.advance(by: TakeCoordinator.stuckAfter + .seconds(10))
            #expect(answer.value == nil, "the file is longer than the take's margin alone")
            #expect(rig.coordinator.line.recognizerHolder == .remote)
            recognizer.endSlowFinishes()
            #expect(await eventually { answer.value != nil })
            #expect(
                answer.value
                    == .success(
                        FileFeed.Heard(text: "from the long file", duration: .seconds(30))))
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D77
    @Test
    func aRequestThatWaitedInLineHasItsWholeMarginOnceHeard() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["hello there", "from the file"], finishHangs: true, slowFinishes: 2,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            try await endATakeTheRecognizerNeverPutsAway(rig)
            let answer = Answered()
            Task {
                answer.value = await rig.coordinator.hear(
                    audio: file, locale: Self.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote
                        && rig.coordinator.line.turnsWaitingForRecognizer == 1
                }, "the request waits for the take still being put away")
            await rig.clock.advance(by: TakeCoordinator.stuckAfter - .seconds(15))
            #expect(!rig.coordinator.line.recognizerStuck)
            recognizer.endCancels()
            try #require(
                await eventually {
                    recognizer.sessionsStarted == 2 && recognizer.finishesWaiting == 1
                }, "the request is heard once the take ahead is put away")
            // ADR 0013 D411
            let due = rig.clock.now.advanced(by: .seconds(1) + TakeCoordinator.stuckAfter)
            try #require(
                await eventually { rig.clock.deadlines.contains(due) },
                "the margin runs from when the request is heard: \(rig.clock.pending)")
            await rig.clock.advance(by: TakeCoordinator.stuckAfter - .seconds(4))
            #expect(answer.value == nil, "the time in line does not count against its margin")
            #expect(rig.coordinator.line.recognizerHolder == .remote)
            recognizer.endSlowFinishes()
            #expect(await eventually { answer.value != nil })
            #expect(
                answer.value
                    == .success(FileFeed.Heard(text: "from the file", duration: .seconds(1))))
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D77
    @Test
    func aRequestWhoseRecognizerNeverFinishesIsAnswered() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let first = try Self.opened(tone)
        let second = try Self.opened(tone)
        defer {
            close(first)
            close(second)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file", "from the next file"], finishHangs: true, slowFinishes: 1)
        try await withRig(recognizer: recognizer) { rig in
            let answer = Answered()
            Task {
                answer.value = await rig.coordinator.hear(
                    audio: first, locale: Self.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote && rig.recognizer.fed >= 50
                })
            let answered = await rig.clock.run(
                budget: .seconds(1) + TakeCoordinator.stuckAfter + .seconds(1)
            ) { answer.value != nil }
            #expect(answered, "nobody cancels the request, and its client still hears an answer")
            #expect(answer.value == .failure(.stuck))
            #expect(await eventually { rig.coordinator.line.recognizerHolder == .nobody })
            let next = Answered()
            #expect(
                await eventually {
                    next.value = await rig.coordinator.hear(
                        audio: second, locale: Self.english, shaped: false
                    ) { _ in }
                    return next.value != .failure(.busy)
                }, "a request after the one that never finished is heard")
            #expect(
                next.value
                    == .success(FileFeed.Heard(text: "from the next file", duration: .seconds(1))))
            #expect(recognizer.violations.isEmpty)
        }
    }
}
