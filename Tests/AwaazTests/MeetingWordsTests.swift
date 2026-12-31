import AwaazContext
import AwaazCore
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0017 D25
nonisolated final class CallWindow: AccessibilityReading {
    static let pid: pid_t = 4242

    private struct State {
        var text: String
        var held: Bool
        var reads = 0
        var readsOnMain = 0
        var waiting = 0
    }

    private let state: Mutex<State>
    private let gate = DispatchSemaphore(value: 0)

    init(_ text: String, held: Bool = false) {
        state = Mutex(State(text: text, held: held))
    }

    var text: String {
        get { state.withLock { $0.text } }
        set { state.withLock { $0.text = newValue } }
    }

    var reads: Int { state.withLock { $0.reads } }
    var readsOnMain: Int { state.withLock { $0.readsOnMain } }
    var waiting: Int { state.withLock { $0.waiting } }

    func hold() {
        state.withLock { $0.held = true }
    }

    func release() {
        let waiting = state.withLock { state in
            state.held = false
            defer { state.waiting = 0 }
            return state.waiting
        }
        for _ in 0..<waiting { gate.signal() }
    }

    func windowText(pid: pid_t) -> String {
        guard pid == Self.pid else { return "" }
        let onMain = Thread.isMainThread
        let (holds, text) = state.withLock { state in
            state.reads += 1
            if onMain { state.readsOnMain += 1 }
            guard state.held, !onMain else { return (false, state.text) }
            guard !onSwiftPool else {
                Issue.record("a held window read would hold a thread of the Swift pool")
                return (false, state.text)
            }
            state.waiting += 1
            return (true, state.text)
        }
        if holds { gate.wait() }
        return text
    }

    func frontmostApp() -> FrontmostApp? {
        FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42)
    }

    func windowTitle(pid: pid_t) -> String? { "Untitled" }

    func focusedText() -> FocusedText { FocusedText() }
}

// ADR 0017 D25
@MainActor @Suite struct MeetingWordsTests {
    nonisolated static let said: [Int: String] = [
        30: "so vilsar shared the deck", 40: "and binkut will ship it",
        50: "the cloud costs went up", 60: "so Karim shared the deck",
        70: "deploy it to zersel today",
    ]

    static let claudeChat = "I asked Claude to look at it, then Claude fixed it"

    static let tiles = "Orlen Pask\nVelsar Okonji\nChat\nOrlen Pask: the deck is up"

    static func recognizer() -> FakeRecognizer {
        FakeRecognizer(takes: ["hello there"]) { samples in
            said[Int(((samples.map(abs).max() ?? 0) * 100).rounded())] ?? ""
        }
    }

    private func lines(_ call: FakeCall, _ loudness: [Float]) {
        call.them.pause(0.5)
        for level in loudness {
            call.them.say(2, loudness: level)
            call.them.pause(3)
        }
        call.you.pause(0.5 + 5 * Double(loudness.count))
    }

    private func twoLines(_ call: FakeCall, second: Float = 0.4) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(3)
        call.them.say(2, loudness: second)
        call.them.pause(3)
        call.you.pause(10.5)
    }

    @Test func aKnownNameFixesALineHeardWithANearMissOfIt() async throws {
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer()) { call in
            twoLines(call)
            try await call.start()
            call.meetings.know(["Velsar Okonji", "Benkat Ruhl"])
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == ["so Velsar shared the deck", "and Benkat will ship it"])
            #expect(call.heard == ["so vilsar shared the deck", "and binkut will ship it"])
        }
    }

    @Test(arguments: [true, false])
    func aNameInTheCallWindowFixesALine(usesScreenWords: Bool) async throws {
        let window = CallWindow(Self.tiles)
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            call.meetings.settings.usesScreenWords = usesScreenWords
            twoLines(call)
            try await call.start()
            try #require(
                await eventually {
                    window.reads == (usesScreenWords ? 1 : 0) && !call.meetings.readsCallWindow
                },
                "the first read has landed")
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            let first = usesScreenWords ? "so Velsar shared the deck" : "so vilsar shared the deck"
            #expect(call.lines.map(\.text) == [first, "and binkut will ship it"])
            #expect(call.heard == ["so vilsar shared the deck", "and binkut will ship it"])
            #expect(window.reads == (usesScreenWords ? 1 : 0))
        }
    }

    @Test func theCallWindowIsReadAgainEachMinute() async throws {
        let window = CallWindow("Orlen Pask")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            twoLines(call, second: 0.3)
            let clock = call.rig.clock
            let minute = clock.now.advanced(by: .seconds(60))
            try await call.start()
            try #require(await eventually { window.reads == 1 })
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            #expect(call.lines.first?.text == "so vilsar shared the deck")
            window.text = Self.tiles
            try #require(
                await eventually {
                    !call.meetings.readsCallWindow && clock.deadlines.contains(minute)
                }, "the first read has landed and the minute's wake is set")
            await clock.advance(by: .seconds(59))
            #expect(window.reads == 1)
            await clock.advance(by: .seconds(1))
            try #require(await eventually { window.reads == 2 })
            try #require(
                await eventually { !call.meetings.readsCallWindow }, "the minute's read has landed")
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(call.lines.last?.text == "so Velsar shared the deck")
            #expect(call.lines.last?.heard == "so vilsar shared the deck")
            let woken = clock.woken
            await clock.advance(by: .seconds(600))
            #expect(window.reads == 2, "nothing reads the window between calls")
            #expect(clock.woken == woken)
        }
    }

    // ADR 0013 D457
    @Test func theWindowReadIsOffTheMainActorAndNeverHoldsUpAPress() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            call.them.pause(2)
            call.you.pause(2)
            try await call.start()
            try #require(
                await eventually { window.waiting == 1 }, "the read is held off the main actor")
            call.rig.key.press(at: 0)
            #expect(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.rig.key.release(at: 1)
            #expect(await eventually { call.rig.storedTakes() == 1 })
            #expect(window.waiting == 1, "the take ran while the call window was still being read")
            #expect(try call.rig.store.takes(limit: 1).first?.rawText == "hello there")
            window.release()
            await call.meetings.stop()
            #expect(window.reads == 1)
            #expect(window.readsOnMain == 0)
        }
    }

    @Test func aLineHeardWhileTheWindowIsReadAgainIsCorrectedWithTheWordsReadBefore() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            twoLines(call)
            let clock = call.rig.clock
            let minute = clock.now.advanced(by: .seconds(60))
            try await call.start()
            try #require(await eventually { window.waiting == 1 })
            window.release()
            try #require(
                await eventually { !call.meetings.readsCallWindow },
                "the first read has landed, so the minute's wake does not skip its read")
            window.hold()
            window.text = "Orlen Pask\nBenkat Ruhl"
            try #require(await eventually { clock.deadlines.contains(minute) })
            await clock.advance(by: .seconds(60))
            try #require(await eventually { window.waiting == 1 }, "the minute's read starts")
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 }, "no line waits for the read")
            #expect(window.waiting == 1)
            #expect(call.lines.first?.text == "so Velsar shared the deck")
            window.release()
            try #require(
                await eventually { !call.meetings.readsCallWindow }, "the minute's read has landed")
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(call.lines.last?.text == "and Benkat will ship it")
        }
    }

    // ADR 0017 D14
    @Test
    func aQuitWhileTheWindowIsReadKeepsTheLastLine() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.you.pause(2.5)
            try await call.start()
            try #require(await eventually { window.waiting == 1 })
            call.play(through: 2.5)
            let drain = try #require(call.meetings.drainAtQuit())
            let drained = Finished()
            Task {
                await drain.value
                drained.value = true
            }
            _ = await call.rig.clock.run(budget: MeetingCoordinator.quitDrain) { drained.value }
            call.meetings.endAtQuit()
            window.release()
            #expect(call.lines.map(\.text) == ["so vilsar shared the deck"])
            #expect(call.transcript?.meeting.state == .interrupted)
        }
    }

    // ADR 0017 D13
    @Test
    func aStopWhileTheWindowIsReadEndsWithoutIt() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            twoLines(call)
            try await call.start()
            try #require(await eventually { window.waiting == 1 })
            call.play(through: 10.5)
            let stopped = Finished()
            Task {
                await call.meetings.stop()
                stopped.value = true
            }
            #expect(await eventually { stopped.value }, "Stop ends while the read never returns")
            #expect(window.waiting == 1)
            window.release()
            _ = await eventually { stopped.value }
            #expect(call.lines.count == 2)
            #expect(call.transcript?.meeting.state == .ready)
        }
    }

    @Test func aPausedMeetingDoesNotReadTheCallWindow() async throws {
        let window = CallWindow("Orlen Pask")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            twoLines(call, second: 0.3)
            let clock = call.rig.clock
            let minute = clock.now.advanced(by: .seconds(60))
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            try #require(await eventually { clock.deadlines.contains(minute) })
            call.meetings.pause()
            await clock.advance(by: .seconds(60))
            try #require(await eventually { call.meetings.minute == 1 })
            await call.meetings.stop()
            #expect(window.reads == 1)
        }
    }

    @Test func resumeReadsTheCallWindowAgain() async throws {
        let window = CallWindow("Orlen Pask")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(12.5)
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            #expect(call.lines.first?.text == "so vilsar shared the deck")
            window.text = Self.tiles
            call.meetings.pause()
            call.meetings.resume()
            try #require(
                await eventually { window.reads == 2 && !call.meetings.readsCallWindow },
                "the resume's read has landed")
            call.play(through: 12.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(window.reads == 2)
            #expect(call.lines.last?.text == "so Velsar shared the deck")
        }
    }

    @Test func aCallInABrowserNeverReadsItsWindow() async throws {
        let window = CallWindow(Self.tiles)
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            try await call.start(app: "com.google.Chrome")
            await call.meetings.stop()
            #expect(window.reads == 0)
        }
    }

    @Test func noReadForALanguageTheDictionarySkips() async throws {
        let window = CallWindow(Self.tiles)
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            call.meetings.settings.locale = Locale(identifier: "fr_FR")
            try await call.start()
            await call.meetings.stop()
            #expect(window.reads == 0)
        }
    }

    @Test func turningNamesOnScreenOffMidCallStopsUsingTheWindow() async throws {
        let window = CallWindow(Self.tiles + "\nBenkat Ruhl")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            twoLines(call)
            try await call.start()
            try #require(
                await eventually { window.reads == 1 && !call.meetings.readsCallWindow },
                "the first read has landed")
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            #expect(call.lines.first?.text == "so Velsar shared the deck")
            call.meetings.settings.usesScreenWords = false
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(call.lines.last?.text == "and binkut will ship it")
        }
    }

    @Test func aReadForAnEarlierCallDoesNotApplyToTheNextOne() async throws {
        let window = CallWindow("Orlen Pask")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            twoLines(call, second: 0.3)
            try await call.start()
            let earlier = try #require(call.meeting)
            await call.meetings.stop()
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            #expect(!call.meetings.useWindow(ScreenWords(text: Self.tiles), readFor: earlier))
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == Array(repeating: "so vilsar shared the deck", count: 2))
        }
    }

    @Test func aWordAddedToTheDictionaryMidCallCorrectsTheNextLine() async throws {
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer()) { call in
            call.rig.vocabulary.store = call.rig.store
            twoLines(call)
            try await call.start()
            call.meetings.know(["Velsar Okonji"])
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            call.rig.vocabulary.apply([.addWord("Benkat")])
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == ["so Velsar shared the deck", "and Benkat will ship it"])
        }
    }

    @Test func aWindowWordNeverReplacesACommonHeardWord() async throws {
        let window = CallWindow(Self.claudeChat)
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            lines(call, [0.5])
            try await call.start()
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.lines.map(\.text) == ["the cloud costs went up"])
        }
    }

    @Test func aWindowNameStillFixesARareHearingOfIt() async throws {
        let window = CallWindow("ask Kerim about it, then Kerim replied")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            lines(call, [0.6])
            try await call.start()
            try #require(
                await eventually { window.reads == 1 && !call.meetings.readsCallWindow },
                "the first read has landed")
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.lines.map(\.text) == ["so Kerim shared the deck"])
        }
    }

    @Test func aDictionaryWordInTheWindowStillCorrectsACommonHearing() async throws {
        let window = CallWindow(Self.claudeChat + "\nVelsar Okonji")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            call.rig.vocabulary.store = call.rig.store
            call.rig.vocabulary.apply([.addWord("Claude")])
            lines(call, [0.5])
            try await call.start()
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.lines.map(\.text) == ["the Claude costs went up"])
        }
    }

    @Test func aGivenNameStillCorrectsACommonHearing() async throws {
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer()) { call in
            lines(call, [0.5])
            try await call.start()
            call.meetings.know(["Clowd Ferris"])
            call.play(through: 5.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.lines.map(\.text) == ["the Clowd costs went up"])
        }
    }

    @Test func aReadThatLandsWhilePausedIsNotUsed() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(8)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(15.5)
            try await call.start()
            try #require(await eventually { window.waiting == 1 })
            call.rig.recognizer.holdPieces()
            call.play(through: 5.5)
            try #require(await eventually { call.rig.recognizer.piecesWaiting == 1 })
            call.meetings.pause()
            window.release()
            call.rig.recognizer.releasePieces()
            try #require(await eventually { call.lines.count == 1 })
            #expect(call.lines.first?.text == "so vilsar shared the deck")
            window.text = "Orlen Pask\nBenkat Ruhl"
            call.meetings.resume()
            try #require(
                await eventually { window.reads == 2 && !call.meetings.readsCallWindow },
                "the resume's read has landed")
            call.play(through: 15.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(window.reads == 2)
            #expect(call.lines.last?.text == "and Benkat will ship it")
        }
    }

    @Test func aReadInFlightAcrossPauseAndResumeIsDroppedAndTheWindowReadAgain() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            twoLines(call)
            try await call.start()
            try #require(await eventually { window.waiting == 1 })
            call.meetings.pause()
            window.text = "Orlen Pask\nBenkat Ruhl"
            call.meetings.resume()
            window.release()
            try #require(await eventually { window.reads == 2 }, "the window is read again")
            try #require(
                await eventually { !call.meetings.readsCallWindow }, "the second read has landed")
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == ["so vilsar shared the deck", "and Benkat will ship it"])
        }
    }

    @Test func aReadThatCrossedAPauseStartsNoReadWhileTheMeetingStops() async throws {
        let window = CallWindow(Self.tiles, held: true)
        try await MeetingCoordinatorTests().withCall(
            recognizer: Self.recognizer(), releaseHolds: { window.release() }, window: window
        ) { call in
            twoLines(call)
            try await call.start()
            let recording = try #require(call.meetings.recording)
            try #require(await eventually { window.waiting == 1 })
            call.meetings.pause()
            call.meetings.resume()
            call.rig.recognizer.holdPieces()
            call.play(through: 5.5)
            try #require(await eventually { call.rig.recognizer.piecesInEngine == 1 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { call.meetings.phase == .stopping(recording) })
            window.release()
            try #require(await eventually { !call.meetings.readsCallWindow })
            #expect(window.reads == 1, "a read started while the meeting stopped")
            call.rig.recognizer.releasePieces()
            await stopping.value
        }
    }

    @Test func namesGivenMidCallCorrectTheNextLine() async throws {
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer()) { call in
            twoLines(call)
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            call.meetings.know(["Benkat Ruhl"])
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == ["so vilsar shared the deck", "and Benkat will ship it"])
        }
    }

    @Test func aLearnedRuleLeavingTheMatcherMidCallStopsCorrecting() async throws {
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer()) { call in
            let learning = call.rig.coordinator.learning
            try call.rig.store.learnReplacement(
                Replacement(spoken: "zersell", written: "Zercel"), appName: "Slack")
            call.rig.vocabulary.store = call.rig.store
            learning.store = call.rig.store
            try #require(
                await eventually {
                    !learning.matcherReplacements(call.rig.vocabulary.vocabulary).isEmpty
                })
            lines(call, [0.7, 0.7])
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { call.lines.count == 1 })
            learning.store = nil
            #expect(learning.matcherReplacements(call.rig.vocabulary.vocabulary).isEmpty)
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(
                call.lines.map(\.text) == [
                    "deploy it to Zercel today", "deploy it to zersel today",
                ])
        }
    }

    @Test func withNoNamesAndAnEmptyWindowALineIsShapedAsBefore() async throws {
        let window = CallWindow("")
        try await MeetingCoordinatorTests().withCall(recognizer: Self.recognizer(), window: window)
        { call in
            call.rig.vocabulary.store = call.rig.store
            call.rig.vocabulary.apply([.addWord("Benkat")])
            call.rig.vocabulary.apply([
                .setReplacement(spoken: "shared the deck", written: "sent the slides")
            ])
            twoLines(call)
            try await call.start()
            call.play(through: 10.5)
            #expect(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(window.reads == 1)
            #expect(
                call.lines.map(\.text) == ["so vilsar sent the slides", "and Benkat will ship it"])
        }
    }
}
