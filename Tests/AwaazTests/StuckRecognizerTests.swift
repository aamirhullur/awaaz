import AwaazRemote
import AwaazStore
import AwaazTestSupport
import Darwin
import Foundation
import Synchronization
import Testing

@testable import Awaaz

extension HotkeyTakeTests {
    static let stuckCaption = "The speech engine is stuck. Quit and reopen Awaaz."

    // ADR 0013 D409
    static let putAwayTimer = "Awaaz.RecognizerLine.puttingAway"

    nonisolated final class Gate: Sendable {
        private let state = Mutex<(open: Bool, waiting: [CheckedContinuation<Void, Never>])>(
            (false, []))

        func wait() async {
            await withCheckedContinuation { continuation in
                let open = state.withLock { state in
                    if !state.open { state.waiting.append(continuation) }
                    return state.open
                }
                if open { continuation.resume() }
            }
        }

        func open() {
            let waiting = state.withLock { state in
                state.open = true
                defer { state.waiting = [] }
                return state.waiting
            }
            for continuation in waiting { continuation.resume() }
        }
    }

    func endATakeTheRecognizerNeverPutsAway(_ rig: Rig) async throws {
        rig.key.press(at: 0)
        try #require(await eventually { rig.recognizer.sessionsStarted == 1 })
        rig.key.release(at: 1)
        try #require(
            await rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                rig.recognizer.cancelsWaiting == 1
                    && rig.coordinator.line.recognizerHolder == .nobody
            }, "the take ended and the recognizer has not put it away")
    }

    func stickTheRecognizer(_ rig: Rig) async throws {
        try await endATakeTheRecognizerNeverPutsAway(rig)
        try #require(
            await rig.clock.run(budget: TakeCoordinator.stuckAfter + .seconds(1)) {
                rig.coordinator.line.recognizerStuck
            }, "the put-away passed its deadline")
    }

    // ADR 0002 D194
    func typeATakeWhoseEngineIsStillBusy(_ rig: Rig) async throws {
        rig.key.press(at: 0)
        try #require(await eventually { rig.recognizer.sessionsStarted == 1 })
        rig.key.release(at: 1)
        try #require(
            await eventually {
                (try? rig.store.takes(limit: 1).first?.finalText.contains("hello there")) == true
            }, "the take is typed and saved")
        try #require(
            await eventually {
                rig.recognizer.putAwaysWaiting == 1
                    && rig.coordinator.line.recognizerHolder == .nobody
            }, "the engine it used is still busy")
    }

    // ADR 0002 D194
    @Test
    func aTakeIsTypedBeforeItsEngineIsFreeAndTheNextOneWaitsForIt() async throws {
        let recognizer = FakeRecognizer(takes: ["hello there", "and again"], holdsPutAways: true)
        try await withRig(recognizer: recognizer) { rig in
            defer { recognizer.endPutAways() }
            try await typeATakeWhoseEngineIsStillBusy(rig)
            rig.key.press(at: 10)
            try #require(
                await eventually { rig.coordinator.line.turnsWaitingForRecognizer == 1 },
                "the next take waits in line")
            #expect(recognizer.sessionsStarted == 1)
            recognizer.endPutAways()
            try #require(await eventually { recognizer.sessionsStarted == 2 })
            rig.key.release(at: 11)
            #expect(
                await eventually {
                    (try? rig.store.takes(limit: 1).first?.finalText.contains("and again")) == true
                }, "the next take is heard once the engine is free")
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0002 D194
    @Test
    func anEngineNeverFreeAfterItsTakeIsTypedIsFoundStuck() async throws {
        let recognizer = FakeRecognizer(takes: ["hello there", "and again"], holdsPutAways: true)
        try await withRig(recognizer: recognizer) { rig in
            defer { recognizer.endPutAways() }
            try await typeATakeWhoseEngineIsStillBusy(rig)
            try #require(
                await rig.clock.run(budget: TakeCoordinator.stuckAfter + .seconds(1)) {
                    rig.coordinator.line.recognizerStuck
                }, "the put-away passed its deadline")
            rig.key.press(at: 10)
            rig.key.release(at: 11)
            #expect(await eventually { rig.announcements.said.contains(Self.stuckCaption) })
            #expect(recognizer.sessionsStarted == 1, "the take never reached the stuck recognizer")
            recognizer.endPutAways()
            #expect(await eventually { !rig.coordinator.line.recognizerStuck })
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0002 D194
    @Test
    func aRequestIsAnsweredOnceItsEngineIsFree() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(takes: ["from the file"], holdsPutAways: true)
        try await withRig(recognizer: recognizer) { rig in
            let answer = Answered()
            Task {
                answer.value = await rig.coordinator.hear(
                    audio: file, locale: Self.english, shaped: false
                ) { _ in }
            }
            let waited = await eventually { recognizer.putAwaysWaiting == 1 }
            #expect(waited, "the request's turn waits for the engine")
            #expect(answer.value == nil)
            recognizer.endPutAways()
            #expect(await eventually { answer.value != nil })
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D76
    @Test
    func aTakeWhileTheRecognizerIsStuckSaysSoAtOnce() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there", "and again"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            try await stickTheRecognizer(rig)
            rig.key.press(at: 10)
            rig.key.release(at: 11)
            let told = await eventually { rig.announcements.said.contains(Self.stuckCaption) }
            let started = recognizer.sessionsStarted
            recognizer.endCancels()
            #expect(told, "the take says the engine is stuck without waiting on it")
            #expect(started == 1, "the take never reached the stuck recognizer")
            #expect(await eventually { !rig.coordinator.line.recognizerStuck })
            rig.key.press(at: 20)
            try #require(await eventually { recognizer.sessionsStarted == 2 })
            rig.key.release(at: 21)
            #expect(
                await eventually {
                    (try? rig.store.takes(limit: 1).first?.finalText.contains("and again")) == true
                }, "a take after the recognizer came back is heard")
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D76
    @Test
    func aTakeWaitingOnATurnThatGetsStuckSaysSo() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there", "and again"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        let putAway = Gate()
        let timer = Self.putAwayTimer
        let clock = TestClock(startsLate: { setBy in
            if setBy == timer { await putAway.wait() }
        })
        try await withRig(recognizer: recognizer, clock: clock) { rig in
            defer { putAway.open() }
            try await endATakeTheRecognizerNeverPutsAway(rig)
            putAway.open()
            try #require(
                await eventually { rig.clock.pending.contains { $0.hasSuffix("set by \(timer)") } },
                "the put-away's timer has started: \(rig.clock.pending)")
            await rig.clock.advance(by: TakeCoordinator.stuckAfter - .seconds(5))
            rig.key.press(at: 10)
            try #require(await eventually { rig.coordinator.hasTakeInFlight })
            rig.key.release(at: 11)
            try #require(
                await rig.clock.run(budget: .seconds(6)) { rig.coordinator.line.recognizerStuck },
                "the earlier take's put-away passed its deadline")
            let told = await eventually { rig.announcements.said.contains(Self.stuckCaption) }
            let started = recognizer.sessionsStarted
            recognizer.endCancels()
            #expect(told, "the take waiting in line says the engine is stuck once it is")
            #expect(started == 1, "the take never reached the stuck recognizer")
            #expect(await eventually { !rig.coordinator.line.recognizerStuck })
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D76
    @Test
    func aRequestWhileTheRecognizerIsStuckIsAnsweredAtOnce() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["hello there", "from the file"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            try await stickTheRecognizer(rig)
            let answer = Answered()
            Task {
                answer.value = await rig.coordinator.hear(
                    audio: file, locale: Self.english, shaped: false
                ) { _ in }
            }
            let answered = await eventually { answer.value != nil }
            let started = recognizer.sessionsStarted
            recognizer.endCancels()
            #expect(answered, "the client hears the engine is stuck, not silence")
            #expect(answer.value == .failure(.stuck))
            #expect(started == 1, "the request never reached the stuck recognizer")
            #expect(await eventually { !rig.coordinator.line.recognizerStuck })
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D76
    @Test
    func aRequestCancelledInLineKeepsItsPlaceBehindAPutAway() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["hello there", "and again"], finishHangs: true, slowFinishes: 1,
            holdsCancels: true)
        try await withRig(recognizer: recognizer) { rig in
            try await endATakeTheRecognizerNeverPutsAway(rig)
            let request = Task {
                await rig.coordinator.hear(audio: file, locale: Self.english, shaped: false) {
                    _ in
                }
            }
            try #require(
                await eventually {
                    rig.coordinator.line.recognizerHolder == .remote
                        && rig.coordinator.line.turnsWaitingForRecognizer == 1
                }, "the request waits for the take still being put away")
            rig.key.press(at: 10)
            #expect(await request.value == .failure(.cancelled))
            let queued = await eventually { rig.coordinator.line.turnsWaitingForRecognizer == 2 }
            let started = recognizer.sessionsStarted
            recognizer.endCancels()
            rig.key.release(at: 11)
            #expect(
                queued,
                "the cancelled request still waits for the take ahead, and the new take waits behind it"
            )
            #expect(started == 1, "the new take did not start beside the take still being put away")
            #expect(
                await eventually {
                    (try? rig.store.takes(limit: 1).first?.finalText.contains("and again")) == true
                }, "the new take is heard once the take ahead is put away")
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D76
    @Test
    func aRequestInLineWhenTheRecognizerGetsStuckIsToldSo() async throws {
        let tone = try Self.toneFile(seconds: 1)
        let file = try Self.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["hello there", "from the file"], finishHangs: true, slowFinishes: 1,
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
                await eventually { rig.coordinator.line.turnsWaitingForRecognizer == 1 },
                "the request waits for the take still being put away")
            try #require(
                await rig.clock.run(budget: TakeCoordinator.stuckAfter + .seconds(1)) {
                    rig.coordinator.line.recognizerStuck
                }, "the take's put-away passed its deadline")
            let answered = await eventually { answer.value != nil }
            let started = recognizer.sessionsStarted
            recognizer.endCancels()
            #expect(answered, "the request in line hears the engine is stuck once it is")
            #expect(answer.value == .failure(.stuck))
            #expect(started == 1, "the request never reached the stuck recognizer")
            #expect(await eventually { !rig.coordinator.line.recognizerStuck })
            #expect(recognizer.violations.isEmpty)
        }
    }
}
