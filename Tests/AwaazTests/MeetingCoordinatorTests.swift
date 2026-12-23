import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazRemote
import AwaazSpeakers
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

// ADR 0013 D322
nonisolated final class HostNow: Sendable {
    static let origin: Double = 1_000
    private let seconds = Mutex(0.0)

    var now: Double {
        get { seconds.withLock { $0 } }
        set { seconds.withLock { $0 = newValue } }
    }

    func hostTime() -> UInt64 {
        AVAudioTime.hostTime(forSeconds: Self.origin + now)
    }
}

// ADR 0017 D17
nonisolated final class NewestFirst: TaskExecutor {
    private let ready = Mutex<[UnownedJob]>([])

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        ready.withLock { $0.append(job) }
    }

    func runUntilIdle() {
        while let job = ready.withLock({ $0.popLast() }) {
            job.runSynchronously(on: asUnownedTaskExecutor())
        }
    }
}

struct Voice {
    static let rate = 16_000.0

    private(set) var buffers: [(at: Double, buffer: CapturedBuffer)] = []
    private(set) var at: Double = 0
    private var sample = 0

    mutating func say(_ seconds: Double, loudness: Float) {
        add(seconds) { index in
            loudness * Float(sin(2 * Double.pi * 220 * Double(index) / Self.rate))
        }
    }

    mutating func pause(_ seconds: Double) {
        add(seconds) { _ in 0 }
    }

    mutating func play(_ samples: [Float]) {
        let first = sample
        add(Double(samples.count) / Self.rate) { samples[$0 - first] }
    }

    private mutating func add(_ seconds: Double, _ value: (Int) -> Float) {
        let frames = Int((seconds * Self.rate).rounded())
        var written = 0
        while written < frames {
            let count = min(320, frames - written)
            guard
                let pcm = AVAudioPCMBuffer(
                    pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(count)),
                let data = pcm.floatChannelData?[0]
            else { return }
            pcm.frameLength = AVAudioFrameCount(count)
            for frame in 0..<count {
                data[frame] = value(sample + frame)
            }
            let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: HostNow.origin + at))
            buffers.append(
                (at, CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))))
            sample += count
            written += count
            at += Double(count) / Self.rate
        }
    }
}

final class Speakers {
    var route: OutputRoute

    init(_ route: OutputRoute) {
        self.route = route
    }
}

// ADR 0017 D50
final class Tapped {
    var apps: [String?] = []
}

final class FakeCall {
    static let app = "com.example.call"

    let rig: HotkeyTakeTests.Rig
    let meetings: MeetingCoordinator
    let callTrack: FakeTrack
    let youTrack: FakeTrack
    let inputUse: FakeInputUse
    let host: HostNow
    // ADR 0017 D50
    let tapped: Tapped
    var them = Voice()
    var you = Voice()
    private(set) var meeting: UUID?
    private(set) var played = 0.0
    // ADR 0017 D47
    private(set) var recordedFrom = 0.0

    init(
        rig: HotkeyTakeTests.Rig, meetings: MeetingCoordinator, callTrack: FakeTrack,
        youTrack: FakeTrack, inputUse: FakeInputUse, host: HostNow, tapped: Tapped = Tapped()
    ) {
        self.rig = rig
        self.meetings = meetings
        self.callTrack = callTrack
        self.youTrack = youTrack
        self.inputUse = inputUse
        self.host = host
        self.tapped = tapped
    }

    func start(app: String = FakeCall.app) async throws {
        try await start(.found(app: app, name: "Call"))
    }

    // ADR 0017 D50
    func start(_ source: MeetingCoordinator.Source) async throws {
        try #require(await meetings.start(source))
        meeting = meetings.recording?.id
        recordedFrom = played
    }

    func play(through seconds: Double) {
        let due =
            (them.buffers.map { (callTrack, $0) } + you.buffers.map { (youTrack, $0) })
            .filter { $0.1.at >= played && $0.1.at < seconds }
            .sorted { $0.1.at < $1.1.at }
        for (track, item) in due {
            host.now = item.at + Double(item.buffer.buffer.frameLength) / Voice.rate
            track.deliver(item.buffer)
        }
        host.now = seconds
        played = seconds
    }

    var transcript: MeetingTranscript? {
        meeting.flatMap { try? rig.store.meeting(id: $0) }
    }

    var lines: [MeetingLineRecord] { transcript?.lines ?? [] }

    var heard: [String] { lines.map(\.heard) }

    var isRecording: Bool {
        if case .recording = meetings.phase { true } else { false }
    }
}

// ADR 0017 D16
nonisolated final class LoadingEngine: PieceHearing {
    private struct State {
        var loaded: Bool?
        var refusals = 0
        var waiting: [CheckedContinuation<Bool, Never>] = []
    }

    private let state = Mutex(State())
    private let engine: FakeRecognizer

    init(_ engine: FakeRecognizer) {
        self.engine = engine
    }

    var refusals: Int { state.withLock { $0.refusals } }
    var waiting: Int { state.withLock { $0.waiting.count } }

    func hear(piece samples: [Float]) async throws -> HeardPiece {
        let loaded = state.withLock { state in
            if state.loaded != true { state.refusals += 1 }
            return state.loaded == true
        }
        guard loaded else { throw RecognitionError.modelsPreparing }
        return try await engine.hear(piece: samples)
    }

    func piecesReady() async -> Bool {
        await withCheckedContinuation { (waiter: CheckedContinuation<Bool, Never>) in
            let loaded = state.withLock { state -> Bool? in
                if state.loaded == nil { state.waiting.append(waiter) }
                return state.loaded
            }
            if let loaded { waiter.resume(returning: loaded) }
        }
    }

    func load() { settle(loaded: true) }

    func fail() { settle(loaded: false) }

    private func settle(loaded: Bool) {
        let waiting = state.withLock { state in
            state.loaded = loaded
            defer { state.waiting.removeAll() }
            return state.waiting
        }
        for waiter in waiting { waiter.resume(returning: loaded) }
    }
}

nonisolated final class BrokenEngine: PieceHearing {
    struct Broken: Error {}

    private let count = Mutex(0)

    var calls: Int { count.withLock { $0 } }

    func hear(piece samples: [Float]) async throws -> HeardPiece {
        count.withLock { $0 += 1 }
        throw Broken()
    }

    func piecesReady() async -> Bool { true }
}

final class Finished {
    var value = false
}

final class Answered {
    var value: Result<FileFeed.Heard, TranscribeFailure>?
}

nonisolated final class HeardOrder: Sendable {
    private let texts = Mutex<[String]>([])

    var all: [String] { texts.withLock { $0 } }

    func add(_ text: String) -> String {
        texts.withLock { $0.append(text) }
        return text
    }
}

// ADR 0017 D9
@MainActor @Suite struct MeetingCoordinatorTests {
    nonisolated static let said: [Int: String] = [
        30: "welcome to awaz", 20: "yes I hear you", 40: "great let us begin",
        6: "welcome to awaz", 50: "this is dictation", 25: "after the take",
    ]

    nonisolated static func heard(_ samples: [Float]) -> String {
        let peak = samples.map(abs).max() ?? 0
        return said[Int((peak * 100).rounded())] ?? ""
    }

    static func recognizer(_ takes: [String] = ["hello there"]) -> FakeRecognizer {
        FakeRecognizer(takes: takes, hears: { heard($0) })
    }

    func withCall(
        recognizer: FakeRecognizer = recognizer(), pieces: (any PieceHearing)? = nil,
        route: OutputRoute = .headphones, keyboard: KeyboardFocus? = nil,
        voices: @escaping @Sendable () -> sending (any VoiceSorting)? = { nil },
        releaseHolds: () -> Void = {},
        window: CallWindow? = nil,
        calendar: any MeetingCalendar = NoCalendar(),
        systemAudio: @escaping @Sendable () async -> Bool? = { true },
        open: @escaping (URL) -> Void = { _ in },
        callApps: Set<String> = [FakeCall.app],
        youFails: CaptureError? = nil,
        youFailures: Int = .max,
        askMicrophone: @escaping () async -> Bool = { false },
        _ body: (FakeCall) async throws -> Void
    ) async throws {
        try await HotkeyTakeTests().withRig(
            recognizer: recognizer, pieces: pieces, keyboard: keyboard,
            accessibility: window ?? FakeAccessibility()
        ) { rig in
            let callTrack = FakeTrack()
            let youTrack = FakeTrack(failing: youFails, times: youFailures)
            let inputUse = FakeInputUse(callApps)
            let host = HostNow()
            let speakers = Speakers(route)
            let tapped = Tapped()
            var parts = MeetingCoordinator.Parts()
            parts.callTrack = { app in
                tapped.apps.append(app)
                return callTrack
            }
            parts.youTrack = { _ in youTrack }
            parts.inputUse = inputUse
            parts.route = { speakers.route }
            parts.clock = rig.clock
            parts.hostTime = { _ in host.hostTime() }
            parts.voices = voices
            parts.process = { _ in window.map { _ in CallWindow.pid } }
            parts.calendar = calendar
            parts.systemAudio = systemAudio
            parts.open = open
            parts.askMicrophone = askMicrophone
            let meetings = MeetingCoordinator(
                takes: rig.coordinator, settings: rig.coordinator.settings, parts: parts)
            // ADR 0013 D432
            rig.wait(for: Leftovers(meetings))
            await meetings.open(rig.store)
            let call = FakeCall(
                rig: rig, meetings: meetings, callTrack: callTrack, youTrack: youTrack,
                inputUse: inputUse, host: host, tapped: tapped)
            do {
                try await body(call)
            } catch {
                releaseHolds()
                rig.recognizer.releasePieces()
                rig.recognizer.endCancels()
                rig.coordinator.stopHotkey()
                Task { await meetings.stop() }
                let settled = await eventually {
                    meetings.phase == .idle && !meetings.hasRunningSpeakerWorker
                        && !rig.coordinator.hasTakeInFlight
                }
                if !settled {
                    Issue.record("the meeting still ran after the test failed; ended it as at Quit")
                    meetings.endAtQuit()
                }
                throw error
            }
            if meetings.recording != nil { await meetings.stop() }
            #expect(meetings.phase == .idle)
            #expect(rig.recognizer.violations.isEmpty)
            #expect(await eventually { !callTrack.isRunning && !youTrack.isRunning })
            #expect(rig.coordinator.dictating == nil)
            #expect(await eventually { inputUse.watchers == 0 })
            #expect(await eventually { rig.coordinator.line.recognizerHolder == .nobody })
        }
    }

    // ADR 0013 D432
    @Test func aMeetingsCoordinatorIsGoneWhenItsTestEnds() async throws {
        var leftovers: Leftovers?
        try await withCall { call in
            leftovers = Leftovers(call.meetings)
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.you.pause(6)
            try await call.start()
            call.play(through: 6)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
        }
        #expect(leftovers?.gone == true, "outlived the test: \(String(describing: leftovers))")
    }

    @Test func aWholeCallBecomesOrderedLinesInTheStore() async throws {
        try await withCall { call in
            call.rig.vocabulary.store = call.rig.store
            call.rig.vocabulary.setReplacement(spoken: "awaz", written: "Awaaz")
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(3)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(5.5)
            try await call.start()
            #expect(call.transcript?.meeting.state == .recording)
            #expect(call.callTrack.isRunning && call.youTrack.isRunning)
            call.play(through: 10)
            #expect(await eventually { call.lines.count == 3 })
            await call.meetings.stop()
            let lines = call.lines
            #expect(call.heard == ["welcome to awaz", "yes I hear you", "great let us begin"])
            #expect(lines.map(\.track) == [.call, .you, .call])
            #expect(lines.first?.text == "welcome to Awaaz")
            #expect(lines.map(\.start) == lines.map(\.start).sorted())
            #expect(abs((lines.first?.start ?? 0) - 0.3) < 0.1)
            #expect(lines.allSatisfy { $0.words.count == $0.heard.split(separator: " ").count })
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(call.meetings.linesStored == 3)
            #expect(call.rig.recognizer.piecesHeard == 3)
            #expect(call.callTrack.stops == 1 && call.youTrack.stops == 1)
            #expect(call.rig.storedTakes() == 0)
            let files = Self.files(in: call.rig.store.directory)
            #expect(!files.isEmpty)
            #expect(files.allSatisfy { $0.hasPrefix("awaaz.sqlite") }, "no audio: \(files)")
        }
    }

    static func files(in folder: URL) -> [String] {
        let found = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        return (found?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .map(\.lastPathComponent)
    }

    // ADR 0001 D72
    @Test func aPressMidPieceStartsTheTakeAtOnceAndKeepsThePiece() async throws {
        try await withCall { call in
            let recognizer = call.rig.recognizer
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(10)
            recognizer.holdPieces()
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            #expect(call.rig.coordinator.line.recognizerHolder == .nobody)
            call.rig.key.press(at: 0)
            #expect(
                await eventually { recognizer.sessionsStarted == 1 },
                "the take starts with the piece still in the engine")
            recognizer.releasePieces()
            call.play(through: 10)
            call.rig.key.release(at: 1)
            #expect(await eventually { call.rig.storedTakes() == 1 })
            let take = try call.rig.store.takes(limit: 1).first
            #expect(take?.rawText == "hello there")
            #expect(await eventually { call.lines.count == 2 })
            #expect(call.heard == ["welcome to awaz", "great let us begin"])
            #expect(recognizer.piecesHeard == 2)
            #expect(recognizer.engine == ["take", "piece", "piece"])
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0017 D15
    @Test func dictationMidCallNeverReachesTheTranscript() async throws {
        try await withCall { call in
            call.them.pause(12)
            call.you.pause(1)
            call.you.say(3, loudness: 0.2)
            call.you.say(2, loudness: 0.5)
            call.you.say(2, loudness: 0.25)
            call.you.pause(4)
            try await call.start()
            call.play(through: 4)
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.play(through: 6)
            call.rig.key.release(at: 2)
            try #require(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 12)
            #expect(await eventually { call.lines.count == 2 })
            let said = call.lines.map(\.text)
            #expect(
                await eventually {
                    call.meetings.excerpt.rows.map(\.content) == [
                        .line(.you, said.first ?? ""), .dictation, .line(.you, said.last ?? ""),
                    ]
                })
            await call.meetings.stop()
            #expect(call.heard == ["yes I hear you", "after the take"])
            let lines = call.lines
            #expect(abs((lines.first?.end ?? 0) - 4) < 0.1, "kept right up to the press")
            #expect(abs((lines.last?.start ?? 0) - 6) < 0.05, "kept again from the release")
            #expect(try call.rig.store.takes(limit: 1).first?.rawText == "hello there")
        }
    }

    // ADR 0017 D4
    @Test(arguments: [(OutputRoute.speakers, 2), (.headphones, 3)])
    func theCallsEchoIsDroppedOnSpeakersOnly(route: OutputRoute, kept: Int) async throws {
        try await withCall(route: route) { call in
            call.them.pause(0.5)
            call.them.say(2.5, loudness: 0.3)
            call.them.pause(5)
            call.you.pause(0.65)
            call.you.say(2.5, loudness: 0.06)
            call.you.pause(1.35)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(2)
            try await call.start()
            call.play(through: 8)
            #expect(await eventually { call.rig.recognizer.piecesHeard == 3 })
            await call.meetings.stop()
            let lines = call.lines
            #expect(lines.count == kept)
            #expect(lines.filter { $0.track == .call }.map(\.heard) == ["welcome to awaz"])
            #expect(lines.last?.heard == "yes I hear you")
            #expect(lines.filter { $0.track == .you }.count == kept - 1)
        }
    }

    // ADR 0017 D10
    @Test func theMeetingEndsFifteenSecondsAfterTheCallAppLeavesTheMicrophone() async throws {
        try await withCall(route: .speakers) { call in
            call.them.pause(20)
            call.you.pause(15)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(3.5)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            call.play(through: 20)
            try #require(
                await eventually { call.heard == ["yes I hear you"] },
                "on speakers the You line waits until the quiet call track is cut past it")
            await call.rig.clock.advance(by: .seconds(14))
            #expect(call.isRecording)
            await call.rig.clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.transcript?.meeting.state == .ready)
            #expect(!call.callTrack.isRunning && !call.youTrack.isRunning)
        }
    }

    // ADR 0017 D10
    @Test func aCallAppBackInsideTheGraceKeepsTheMeetingGoing() async throws {
        try await withCall { call in
            call.them.say(2, loudness: 0.3)
            call.them.pause(1)
            call.you.pause(3)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            await clock.advance(by: .seconds(10))
            call.inputUse.post([FakeCall.app, "com.example.other"])
            #expect(await eventually { !clock.deadlines.contains(graceEnds) })
            call.play(through: 3)
            #expect(await eventually { call.rig.recognizer.piecesHeard == 1 })
            #expect(
                !clock.deadlines.contains(clock.now.advanced(by: MeetingCoordinator.endGrace)),
                "call speech alone starts no grace")
            await clock.advance(by: .seconds(60))
            #expect(call.isRecording)
            #expect(call.callTrack.isRunning)
            let nextGraceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(nextGraceEnds) })
            await clock.advance(by: .seconds(15))
            #expect(await eventually { call.meetings.phase == .idle })
        }
    }

    // ADR 0017 D10
    @Test func aMutedCallAppThatStillPlaysKeepsTheMeetingGoing() async throws {
        try await withCall { call in
            call.you.pause(3)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            await clock.advance(by: .seconds(5))
            call.inputUse.post([], playing: [FakeCall.app])
            #expect(
                await eventually { !clock.deadlines.contains(graceEnds) },
                "muted, the call app still plays the others")
            await clock.advance(by: .seconds(60))
            #expect(call.isRecording)
            let quietEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(quietEnds) })
            await clock.advance(by: .seconds(15))
            #expect(await eventually { call.meetings.phase == .idle })
        }
    }

    // ADR 0017 D10
    @Test func aCallAppThatOnlyPlaysEndsTheMeetingTwoQuietMinutesAfterTheCallWasHeard()
        async throws
    {
        try await withCall { call in
            call.them.say(2, loudness: 0.3)
            call.them.pause(1)
            call.you.pause(3)
            let clock = call.rig.clock
            try await call.start()
            let quiet = Duration.seconds(120)
            let heldEnds = clock.now.advanced(by: quiet + MeetingCoordinator.endGrace)
            call.inputUse.post([], playing: [FakeCall.app])
            try #require(
                await eventually { clock.deadlines.contains(heldEnds) },
                "off the microphone, playing holds the meeting two minutes past the last speech")
            await clock.advance(by: .seconds(60))
            call.play(through: 3)
            let afterSpeech = clock.now.advanced(by: quiet + MeetingCoordinator.endGrace)
            try #require(
                await eventually {
                    call.rig.recognizer.piecesHeard == 1 && clock.deadlines.contains(afterSpeech)
                }, "speech on the call track starts the two minutes over")
            await clock.advance(by: quiet + MeetingCoordinator.endGrace - .seconds(1))
            #expect(call.isRecording)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
        }
    }

    // ADR 0017 D10
    @Test func aMutedCallThatKeepsTalkingNeverEnds() async throws {
        try await withCall { call in
            for _ in 0..<5 {
                call.them.say(2, loudness: 0.3)
                call.them.pause(1)
            }
            call.you.pause(15)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            for turn in 1...5 {
                call.play(through: Double(turn) * 3)
                let restartedEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
                try #require(
                    await eventually {
                        call.rig.recognizer.piecesHeard == turn
                            && clock.deadlines.contains(restartedEnds)
                    })
                await clock.advance(by: .seconds(14))
                try #require(call.isRecording, "still talking after \(turn * 14) s off the mic")
            }
            #expect(await eventually { call.heard.count == 5 })
        }
    }

    // ADR 0017 D10
    @Test func callSpeechInsideTheGraceStartsItOver() async throws {
        try await withCall { call in
            call.them.pause(1)
            call.them.say(2, loudness: 0.3)
            call.them.pause(1)
            call.you.pause(4)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            await clock.advance(by: .seconds(10))
            let restartedEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.play(through: 4)
            try #require(
                await eventually {
                    call.rig.recognizer.piecesHeard == 1
                        && clock.deadlines.contains(restartedEnds)
                })
            await clock.advance(by: .seconds(14))
            #expect(call.isRecording, "the call spoke 14 s ago")
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.heard == ["welcome to awaz"])
            #expect(call.transcript?.meeting.state == .ready)
        }
    }

    // ADR 0017 D10
    @Test func theMicBackAfterCallSpeechCancelsTheRestartedGrace() async throws {
        try await withCall { call in
            call.them.pause(1)
            call.them.say(2, loudness: 0.3)
            call.them.pause(1)
            call.you.pause(4)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            await clock.advance(by: .seconds(10))
            let restartedEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.play(through: 4)
            try #require(
                await eventually {
                    call.rig.recognizer.piecesHeard == 1
                        && clock.deadlines.contains(restartedEnds)
                })
            call.inputUse.post([FakeCall.app])
            #expect(await eventually { !clock.deadlines.contains(restartedEnds) })
            await clock.advance(by: .seconds(60))
            #expect(call.isRecording)
            #expect(call.callTrack.isRunning)
        }
    }

    // ADR 0017 D14
    @Test func quitEndsTheMeetingAndKeepsTheLinesStillHeld() async throws {
        try await withCall(route: .speakers) { call in
            call.them.pause(1)
            call.you.pause(0.5)
            call.you.say(2, loudness: 0.2)
            call.you.pause(1.5)
            try await call.start()
            call.play(through: 4)
            try #require(
                await eventually {
                    call.rig.recognizer.piecesHeard == 1
                        && call.rig.coordinator.line.recognizerHolder == .nobody
                })
            #expect(call.lines.isEmpty, "on speakers a You line waits for the call")
            call.meetings.endAtQuit()
            #expect(call.meetings.phase == .idle)
            #expect(call.heard == ["yes I hear you"])
            #expect(call.transcript?.meeting.state == .interrupted)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(await eventually { !call.callTrack.isRunning && !call.youTrack.isRunning })
        }
    }

    // ADR 0007 D107
    @Test func aMeetingTheAppStoppedInIsInterruptedAtTheNextLaunch() async throws {
        try await withCall { call in
            let left = MeetingRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                appBundleID: FakeCall.app, appName: "Call", locale: "en_US")
            try call.rig.store.createMeeting(left)
            try call.rig.store.appendLine(
                to: left.id, track: .call, start: 1, end: 2, heard: "still here",
                text: "still here", words: [])
            let relaunched = MeetingCoordinator(
                takes: call.rig.coordinator, settings: call.rig.coordinator.settings)
            call.rig.wait(for: Leftovers(relaunched))
            #expect(relaunched.store == nil)
            await relaunched.open(call.rig.store)
            let stored = try call.rig.store.meeting(id: left.id)
            #expect(stored?.meeting.state == .interrupted)
            #expect(stored?.lines.map(\.heard) == ["still here"])
            #expect(relaunched.store != nil)
        }
    }

    // ADR 0017 D9
    @Test func nothingRunsBeforeOrAfterAMeeting() async throws {
        try await withCall { call in
            #expect(call.rig.clock.sleeping == 0)
            #expect(call.inputUse.watchers == 0)
            #expect(call.callTrack.starts == 0 && call.youTrack.starts == 0)
            #expect(call.rig.coordinator.dictating == nil)
            try await call.start()
            #expect(await eventually { call.inputUse.watchers == 1 })
            #expect(call.rig.coordinator.dictating != nil)
            #expect(call.rig.coordinator.meetingApp == call.meetings.recording?.appBundleID)
            #expect(call.rig.coordinator.meetingApp != nil)
            await call.meetings.stop()
            #expect(await eventually { call.inputUse.watchers == 0 })
            #expect(call.rig.clock.sleeping == 0)
            #expect(call.rig.coordinator.dictating == nil)
            #expect(call.rig.coordinator.meetingApp == nil)
            #expect(!call.callTrack.isRunning && !call.youTrack.isRunning)
            #expect(call.meetings.recording == nil)
        }
    }

    // ADR 0017 D19
    @Test func whilePausedTheEndWaitsForResume() async throws {
        try await withCall { call in
            call.them.pause(1)
            for _ in 0..<4 {
                call.them.say(2, loudness: 0.3)
                call.them.pause(1)
            }
            call.you.pause(13)
            let clock = call.rig.clock
            try await call.start()
            let graceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(await eventually { clock.deadlines.contains(graceEnds) })
            call.meetings.pause()
            #expect(
                await eventually { !clock.deadlines.contains(graceEnds) },
                "paused, Awaaz cannot hear whether the call went quiet")
            call.play(through: 13)
            await clock.advance(by: .seconds(30))
            #expect(call.isRecording, "the call talked on, unheard, while paused")
            let resumedGraceEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.meetings.resume()
            try #require(await eventually { clock.deadlines.contains(resumedGraceEnds) })
            await clock.advance(by: .seconds(14))
            #expect(call.isRecording)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.rig.recognizer.piecesHeard == 0, "nothing said while paused is heard")
        }
    }
    // ADR 0017 D19
    @Test func pauseDropsWhatIsSaidWhilePausedAndKeepsTheMeeting() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.25)
            call.them.pause(2.5)
            call.you.pause(5.5)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(7)
            try await call.start()
            let id = try #require(call.meeting)
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 })
            call.meetings.pause()
            #expect(call.meetings.isPaused && !call.meetings.canMark)
            call.play(through: 9)
            call.meetings.resume()
            #expect(!call.meetings.isPaused)
            call.play(through: 14)
            try #require(await eventually { call.lines.count == 2 })
            await call.meetings.stop()
            #expect(call.heard == ["welcome to awaz", "after the take"])
            #expect(call.rig.recognizer.piecesHeard == 2, "nothing said while paused is heard")
            #expect(call.lines.allSatisfy { $0.end <= 4 || $0.start >= 9 })
            #expect(call.transcript?.meeting.id == id)
            #expect(call.callTrack.starts == 1 && call.youTrack.starts == 1)
        }
    }

    // ADR 0017 D19
    @Test func aLineSaidBeforePauseIsKeptWhenItsHearingEndsAfter() async throws {
        let recognizer = Self.recognizer()
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(10)
            recognizer.holdPieces()
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            call.meetings.pause()
            call.play(through: 10)
            recognizer.releasePieces()
            try #require(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.heard == ["welcome to awaz"])
            #expect(recognizer.piecesHeard == 1)
        }
    }

    // ADR 0017 D19
    // ADR 0017 D23
    @Test(arguments: [false, true])
    func aTakeBeginningMidCallGetsTheKeysBackForItsPaste(paused: Bool) async throws {
        let keyboard = KeyboardFocus(holder: FakeFocus.field.pid)
        try await withCall(keyboard: keyboard) { call in
            call.them.pause(6)
            call.you.pause(6)
            try await call.start()
            if paused { call.meetings.pause() }
            keyboard.holder = KeyboardFocus.panel
            call.meetings.takeBegins = { keyboard.holder = FakeFocus.field.pid }
            call.play(through: 1)
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.play(through: 3)
            call.rig.key.release(at: 2)
            try #require(await eventually { call.rig.storedTakes() == 1 })
            #expect(keyboard.pastedInto == [FakeFocus.field.pid])
        }
    }

    @Test func aTakeWhilePausedDoesNotReopenTheYouTrack() async throws {
        try await withCall { call in
            call.them.pause(14)
            call.you.pause(1)
            call.you.say(2, loudness: 0.5)
            call.you.pause(1)
            call.you.say(2, loudness: 0.2)
            call.you.pause(1.5)
            call.you.say(2, loudness: 0.25)
            call.you.pause(4.5)
            try await call.start()
            call.play(through: 0.5)
            call.meetings.pause()
            call.play(through: 1)
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.play(through: 3)
            call.rig.key.release(at: 2)
            try #require(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 6.5)
            call.meetings.resume()
            call.play(through: 14)
            try #require(await eventually { call.lines.count == 1 })
            try #require(await eventually { !call.meetings.excerpt.rows.isEmpty })
            #expect(!call.meetings.excerpt.rows.contains { $0.content == .dictation })
            await call.meetings.stop()
            #expect(call.heard == ["after the take"])
        }
    }

    // ADR 0017 D17
    @Test func aMarkCutsTheAudioSentAfterItHoweverItsTasksAreRun() async {
        var you = Voice()
        you.pause(1)
        you.say(2, loudness: 0.5)
        you.pause(1)
        you.say(2, loudness: 0.25)
        you.pause(2)
        let host = { AVAudioTime.hostTime(forSeconds: HostNow.origin + $0) }
        let anchor = host(0)
        let executor = NewestFirst()
        let (audio, delivering) = AsyncStream<CapturedBuffer>.makeStream()
        let feed = AsyncStream<MeetingCoordinator.Feed>.makeStream()
        let marking = feed.continuation
        let (cuts, sink) = AsyncStream<MeetingCoordinator.Cut>.makeStream()
        let cutting = Task(executorPreference: executor) {
            await MeetingCoordinator.cut(audio, feed: feed, track: .you, anchor: anchor, into: sink)
        }
        executor.runUntilIdle()
        marking.yield(.skip(host(0.5)))
        executor.runUntilIdle()
        for (at, buffer) in you.buffers where at < 3.5 {
            delivering.yield(buffer)
        }
        executor.runUntilIdle()
        marking.yield(.keep(host(3.5)))
        for (at, buffer) in you.buffers where at >= 3.5 {
            delivering.yield(buffer)
        }
        delivering.finish()
        executor.runUntilIdle()
        await cutting.value
        var passed: [Float] = []
        var phrases = 0
        for await cut in cuts {
            for event in cut.events {
                switch event {
                case .audio(_, let samples): passed += samples
                case .ended: phrases += 1
                case .opened, .cut: break
                }
            }
        }
        #expect(phrases == 1)
        #expect(Self.heard(passed) == "after the take")
    }

    // ADR 0017 D21
    @Test func markSavesTheMomentFlagsItsLineAndShowsItsTagForAMoment() async throws {
        try await withCall { call in
            let clock = call.rig.clock
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.you.pause(6)
            await call.meetings.mark()
            try await call.start()
            let id = try #require(call.meeting)
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 })
            let tagEnds = clock.now.advanced(by: MeetingCoordinator.tagHold)
            await call.meetings.mark()
            let marks = try call.rig.store.bookmarks(of: id)
            #expect(marks.count == 1)
            #expect(abs((marks.first ?? 0) - 4) < 0.01)
            #expect(call.meetings.markedMinute == 0)
            let line = try #require(call.meetings.excerpt.rows.first)
            #expect(call.meetings.excerpt.flagged == [line.id])
            try #require(await eventually { clock.deadlines.contains(tagEnds) })
            await clock.advance(by: .milliseconds(1499))
            #expect(call.meetings.markedMinute == 0)
            await clock.advance(by: .milliseconds(1))
            #expect(await eventually { call.meetings.markedMinute == nil })
            call.meetings.pause()
            await call.meetings.mark()
            #expect(try call.rig.store.bookmarks(of: id).count == 1, "no mark while paused")
            #expect(call.meetings.markedMinute == nil)
            await call.meetings.stop()
            #expect(try call.rig.store.bookmarks(of: id).count == 1)
            #expect(clock.sleeping == 0)
        }
    }

    // ADR 0017 D22
    @Test func theCallsLinesAndMarksLeaveThePanelWhenItEnds() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.you.pause(6)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { !call.meetings.excerpt.rows.isEmpty })
            await call.meetings.mark()
            #expect(!call.meetings.excerpt.flagged.isEmpty)
            await call.meetings.stop()
            #expect(
                call.meetings.excerpt == MeetingExcerpt(), "nothing of the call stays in memory")
        }
    }

    // ADR 0017 D20
    @Test func theMinuteCountsOnlyWhileAMeetingRecords() async throws {
        try await withCall { call in
            let clock = call.rig.clock
            let firstMinute = clock.now.advanced(by: .seconds(60))
            try await call.start()
            #expect(call.meetings.minute == 0)
            try #require(await eventually { clock.deadlines.contains(firstMinute) })
            await clock.advance(by: .seconds(59))
            #expect(call.meetings.minute == 0)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.minute == 1 })
            call.meetings.pause()
            let secondMinute = firstMinute.advanced(by: .seconds(60))
            try #require(await eventually { clock.deadlines.contains(secondMinute) })
            await clock.advance(by: .seconds(60))
            #expect(await eventually { call.meetings.minute == 2 }, "paused, the call goes on")
            call.meetings.resume()
            await call.meetings.stop()
            #expect(clock.sleeping == 0)
            let woken = clock.woken
            await clock.advance(by: .seconds(600))
            #expect(clock.woken == woken, "nothing wakes between calls")
        }
    }

    // ADR 0017 D13
    @Test func aStopWhileTheEngineLoadsWaitsForItAndHearsEveryPhrase() async throws {
        let recognizer = Self.recognizer()
        let engine = LoadingEngine(recognizer)
        try await withCall(recognizer: recognizer, pieces: engine) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(3)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(5.5)
            try await call.start()
            call.play(through: 10)
            try #require(await eventually { engine.refusals > 0 })
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually {
                    call.meetings.phase == .idle
                        || (!call.callTrack.isRunning && !call.youTrack.isRunning
                            && engine.waiting > 0)
                })
            engine.load()
            await stopping.value
            #expect(call.heard == ["welcome to awaz", "yes I hear you", "great let us begin"])
            #expect(call.transcript?.meeting.state == .ready)
        }
    }

    // ADR 0017 D13
    @Test func aStopWithNoEngineToHearEndsTheMeetingAtOnce() async throws {
        let recognizer = Self.recognizer()
        let engine = LoadingEngine(recognizer)
        engine.fail()
        try await withCall(recognizer: recognizer, pieces: engine) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            call.play(through: 5.5)
            try #require(await eventually { engine.refusals > 0 })
            await call.meetings.stop()
            #expect(call.lines.isEmpty)
            #expect(call.transcript?.meeting.state == .ready)
            #expect(recognizer.piecesHeard == 0)
        }
    }

    // ADR 0001 D74
    @Test
    func aStopEndsWhenTheLastTakeIsNeverPutAway() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there"], finishHangs: true, holdsCancels: true, hears: { Self.heard($0) }
        )
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            call.rig.key.press(at: 0)
            try #require(await eventually { recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(
                await call.rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                    recognizer.cancelsWaiting == 1
                        && call.rig.coordinator.line.recognizerHolder == .nobody
                }, "the take ended and the recognizer never put it away")
            call.play(through: 5.5)
            try #require(
                await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 1 },
                "the phrase waits for the take to be put away")
            let stopped = Finished()
            Task {
                await call.meetings.stop()
                stopped.value = true
            }
            let ended = await call.rig.clock.run(budget: TakeCoordinator.stuckAfter) {
                stopped.value
            }
            recognizer.endCancels()
            #expect(ended, "Stop ends once the take's put-away is found stuck")
            #expect(await eventually { stopped.value })
            #expect(call.lines.isEmpty, "the phrase the stuck recognizer could not hear is lost")
            #expect(call.transcript?.meeting.state == .ready)
        }
    }

    // ADR 0002 D194
    @Test
    func aPhraseWaitsForTheEngineOfATakeAlreadyTyped() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there"], holdsPutAways: true, hears: { Self.heard($0) })
        try await withCall(recognizer: recognizer) { call in
            defer { recognizer.endPutAways() }
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            call.rig.key.press(at: 0)
            try #require(await eventually { recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(
                await eventually {
                    recognizer.putAwaysWaiting == 1
                        && call.rig.coordinator.line.recognizerHolder == .nobody
                }, "the take is over and its engine is still busy")
            call.play(through: 5.5)
            try #require(
                await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 1 },
                "the phrase waits for the engine")
            #expect(recognizer.violations.isEmpty, "the phrase never asks the busy engine")
            recognizer.endPutAways()
            #expect(await eventually { call.lines.count == 1 })
            #expect(call.heard == ["welcome to awaz"])
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0001 D74
    @Test
    func phrasesWaitOutAStuckRecognizerAndAreHeardOnceItComesBack() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there"], finishHangs: true, holdsCancels: true, hears: { Self.heard($0) }
        )
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(11)
            try await call.start()
            call.rig.key.press(at: 0)
            try #require(await eventually { recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(
                await call.rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                    recognizer.cancelsWaiting == 1
                        && call.rig.coordinator.line.recognizerHolder == .nobody
                }, "the take ended and the recognizer has not put it away")
            call.play(through: 5.5)
            try #require(
                await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 1 },
                "the first phrase waits for the take to be put away")
            try #require(
                await call.rig.clock.run(budget: TakeCoordinator.stuckAfter) {
                    call.rig.coordinator.line.recognizerStuck
                }, "the take's put-away is found stuck")
            try #require(await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 0 })
            #expect(call.lines.isEmpty)
            #expect(call.meetings.hasWindowDue, "the phrase stays queued rather than dropped")
            recognizer.endCancels()
            try #require(await eventually { !call.rig.coordinator.line.recognizerStuck })
            call.play(through: 11)
            #expect(await eventually { call.lines.count == 2 })
            #expect(call.heard == ["welcome to awaz", "great let us begin"])
        }
    }

    // ADR 0001 D74
    @Test
    func aQuitWhileAPhraseWaitsForAPutAwayNeverReachesTheEngine() async throws {
        let recognizer = FakeRecognizer(
            takes: ["hello there"], finishHangs: true, holdsCancels: true, hears: { Self.heard($0) }
        )
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            call.rig.key.press(at: 0)
            try #require(await eventually { recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(
                await call.rig.clock.run(budget: TakeCoordinator.liveLimit + .seconds(1)) {
                    recognizer.cancelsWaiting == 1
                        && call.rig.coordinator.line.recognizerHolder == .nobody
                }, "the take ended and the recognizer has not put it away")
            call.play(through: 5.5)
            try #require(
                await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 1 },
                "the phrase waits for the take to be put away")
            call.meetings.endAtQuit()
            try #require(await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 0 })
            #expect(recognizer.violations.isEmpty, "the cancelled phrase reached the engine")
            #expect(recognizer.piecesHeard == 0)
            recognizer.endCancels()
            #expect(call.transcript?.meeting.state == .interrupted)
        }
    }

    // ADR 0001 D75
    @Test
    func aStopTakesTheRecognizerBackFromALongRemoteRequest() async throws {
        let tone = try HotkeyTakeTests.toneFile(seconds: 1)
        let file = try HotkeyTakeTests.opened(tone)
        let other = open("/dev/null", O_RDONLY | O_CLOEXEC)
        defer {
            close(file)
            close(other)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file"], finishHangs: true, hears: { Self.heard($0) })
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            let answer = Answered()
            Task {
                answer.value = await call.rig.coordinator.hear(
                    audio: file, locale: HotkeyTakeTests.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    call.rig.coordinator.line.recognizerHolder == .remote && recognizer.fed >= 50
                }, "the request holds the recognizer and its finish runs long")
            call.play(through: 5.5)
            try #require(await eventually { call.meetings.hasWindowDue })
            recognizer.holdPieces()
            let stopped = Finished()
            Task {
                await call.meetings.stop()
                stopped.value = true
            }
            let tookBack = await eventually { recognizer.piecesInEngine == 1 }
            #expect(tookBack, "Stop takes the recognizer back for the meeting's last phrase")
            if tookBack {
                let during = await call.rig.coordinator.hear(
                    audio: other, locale: HotkeyTakeTests.english, shaped: false
                ) { _ in }
                #expect(during == .failure(.busy), "a request while the meeting ends is busy")
            } else {
                recognizer.endSlowFinishes()
            }
            recognizer.releasePieces()
            #expect(await call.rig.clock.run { stopped.value })
            #expect(answer.value == .failure(.cancelled), "the request hears it was stopped")
            #expect(call.heard == ["welcome to awaz"])
        }
    }

    // ADR 0001 D75
    @Test
    func aStopEndsWhenTheRemoteRequestItStopsIsNeverPutAway() async throws {
        let tone = try HotkeyTakeTests.toneFile(seconds: 1)
        let file = try HotkeyTakeTests.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        let recognizer = FakeRecognizer(
            takes: ["from the file"], finishHangs: true, holdsCancels: true,
            hears: { Self.heard($0) })
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5.5)
            try await call.start()
            let answer = Answered()
            Task {
                answer.value = await call.rig.coordinator.hear(
                    audio: file, locale: HotkeyTakeTests.english, shaped: false
                ) { _ in }
            }
            try #require(
                await eventually {
                    call.rig.coordinator.line.recognizerHolder == .remote && recognizer.fed >= 50
                }, "the request holds the recognizer and its finish never ends")
            call.play(through: 5.5)
            try #require(await eventually { call.meetings.hasWindowDue })
            let stopped = Finished()
            Task {
                await call.meetings.stop()
                stopped.value = true
            }
            let tookBack = await eventually { call.rig.coordinator.line.piecesAwaitingPutAway == 1 }
            #expect(tookBack, "the phrase waits for the stopped request to be put away")
            if tookBack {
                #expect(
                    await eventually { answer.value == .failure(.cancelled) },
                    "the request hears it was stopped while its recognizer is stuck")
            } else {
                recognizer.endSlowFinishes()
            }
            let ended = await call.rig.clock.run(budget: TakeCoordinator.stuckAfter) {
                stopped.value
            }
            recognizer.endSlowFinishes()
            #expect(ended, "Stop ends once the stopped request's put-away is found stuck")
            #expect(await eventually { stopped.value })
            #expect(call.lines.isEmpty, "the phrase the stuck recognizer could not hear is lost")
            #expect(call.transcript?.meeting.state == .ready)
            #expect(await eventually { !call.rig.coordinator.line.recognizerStuck })
        }
    }

    // ADR 0017 D13
    @Test func aStopWithAPieceInTheEngineAndSpeechStillOpenHearsItAll() async throws {
        try await withCall { call in
            let recognizer = call.rig.recognizer
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.you.pause(3)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(2.5)
            recognizer.holdPieces()
            try await call.start()
            call.play(through: 7)
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually { !call.callTrack.isRunning && !call.youTrack.isRunning })
            recognizer.releasePieces()
            await stopping.value
            #expect(call.heard == ["welcome to awaz", "yes I hear you", "great let us begin"])
            #expect(recognizer.piecesHeard == 3)
        }
    }

    // ADR 0017 D13
    @Test func aStopWhileATakeHoldsTheRecognizerHearsTheQueueAfterIt() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.them.say(2, loudness: 0.4)
            call.them.pause(1)
            call.you.pause(8)
            try await call.start()
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.play(through: 8)
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually { !call.callTrack.isRunning && !call.youTrack.isRunning })
            call.rig.key.release(at: 1)
            await stopping.value
            #expect(call.heard == ["welcome to awaz", "great let us begin"])
            #expect(try call.rig.store.takes(limit: 1).first?.rawText == "hello there")
        }
    }

    // ADR 0001 D71
    @Test func aRemoteRequestGoesAheadWhileAPieceIsHeard() async throws {
        let tone = try HotkeyTakeTests.toneFile(seconds: 1)
        let file = try HotkeyTakeTests.opened(tone)
        defer {
            close(file)
            try? FileManager.default.removeItem(at: tone)
        }
        try await withCall(recognizer: Self.recognizer(["from the file"])) { call in
            let recognizer = call.rig.recognizer
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(1.5)
            call.you.pause(4)
            recognizer.holdPieces()
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            let during = await call.rig.coordinator.hear(
                audio: file, locale: HotkeyTakeTests.english, shaped: false
            ) { _ in }
            recognizer.releasePieces()
            guard case .success(let heard) = during else {
                Issue.record("a remote request during a piece was refused: \(during)")
                return
            }
            #expect(heard.text == "from the file")
            #expect(await eventually { call.lines.count == 1 })
            #expect(call.meetings.recording != nil)
            #expect(recognizer.violations.isEmpty)
        }
    }

    // ADR 0003 D193
    @Test func aPhraseLongerThanTenSecondsIsOneLineHeardInOneWindow() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(11, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(14.5)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.heard == ["welcome to awaz"])
            #expect(call.rig.recognizer.piecesHeard == 1)
            let line = try #require(call.lines.first)
            #expect(abs(line.start - 0.3) < 0.05 && abs(line.end - 11.7) < 0.05)
        }
    }

    nonisolated static func word(_ index: Int) -> Float { Float(10 + index % 40) / 100 }

    nonisolated static func heardWord(_ samples: [Float]) -> String {
        let peak = samples.map(abs).max() ?? 0
        return "w\(Int((peak * 100).rounded()))"
    }

    // ADR 0002 D185
    @Test func aLongTurnTurnsFinalAboutEveryTwelveSecondsAndShowsAsOneRow() async throws {
        let recognizer = FakeRecognizer(takes: ["hello there"], hears: { Self.heardWord($0) })
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            var said: [String] = []
            for index in 0..<53 {
                call.them.say(0.4, loudness: Self.word(index))
                call.them.pause(0.35)
                said.append("w\(Int((Self.word(index) * 100).rounded()))")
            }
            call.them.pause(3)
            call.you.pause(call.them.at)
            try await call.start()
            call.play(through: 20)
            #expect(
                await eventually { call.lines.count >= 1 },
                "the first 12 s turn final while the person still talks")
            call.play(through: call.them.at)
            #expect(await eventually { call.lines.last.map { $0.end >= 40 } == true })
            let lines = call.lines
            #expect(lines.flatMap { $0.heard.split(separator: " ").map(String.init) } == said)
            #expect(lines.count >= 3, "a 40 s turn turns final in steps, not all at its end")
            for (line, next) in zip(lines, lines.dropFirst()) {
                #expect(abs(next.start - line.end) < 1e-6, "the lines of one phrase tile it")
            }
            let rows = call.meetings.excerpt.rows.filter { $0.content.track == .call }
            #expect(rows.count == 1, "the panel shows the turn as one row")
        }
    }

    // ADR 0017 D14
    @Test func quitMidPhraseKeepsItsWords() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(3, loudness: 0.3)
            call.you.pause(3.5)
            try await call.start()
            call.play(through: 3.5)
            let drain = try #require(call.meetings.drainAtQuit())
            await drain.value
            call.meetings.endAtQuit()
            #expect(call.heard == ["welcome to awaz"])
            #expect(call.transcript?.meeting.state == .interrupted)
            #expect(call.meetings.phase == .idle)
        }
    }

    // ADR 0017 D14
    @Test func aQuitDrainEndsInTwoSecondsWhenTheEngineIsStuck() async throws {
        let recognizer = Self.recognizer()
        try await withCall(recognizer: recognizer) { call in
            call.them.pause(0.5)
            call.them.say(3, loudness: 0.3)
            call.you.pause(3.5)
            try await call.start()
            recognizer.holdPieces()
            call.play(through: 3.5)
            let drainEnds = call.rig.clock.now.advanced(by: MeetingCoordinator.quitDrain)
            let drain = try #require(call.meetings.drainAtQuit())
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            try #require(await eventually { call.rig.clock.deadlines.contains(drainEnds) })
            await call.rig.clock.advance(by: MeetingCoordinator.quitDrain)
            await drain.value
            call.meetings.endAtQuit()
            recognizer.releasePieces()
            #expect(call.lines.isEmpty)
            #expect(call.transcript?.meeting.state == .interrupted)
        }
    }

    // ADR 0017 D14
    @Test
    func aQuitDrainEndsInTwoSecondsWhenACaptureNeverStops() async throws {
        try await withCall { call in
            call.them.pause(0.5)
            call.them.say(3, loudness: 0.3)
            call.you.pause(3.5)
            try await call.start()
            call.play(through: 3.5)
            call.callTrack.holdStops()
            let drain = try #require(call.meetings.drainAtQuit())
            let drained = Finished()
            Task {
                await drain.value
                drained.value = true
            }
            let ended = await call.rig.clock.run(budget: MeetingCoordinator.quitDrain) {
                drained.value
            }
            call.meetings.endAtQuit()
            call.callTrack.releaseStops()
            #expect(ended, "Quit ends two seconds after it was asked while a track's stop hangs")
            #expect(await eventually { !call.callTrack.isRunning })
            #expect(call.transcript?.meeting.state == .interrupted)
        }
    }

    // ADR 0017 D14
    @Test func aQuitWhileStopHearsTheLastPhraseStillKeepsItsWords() async throws {
        try await withCall { call in
            let recognizer = call.rig.recognizer
            call.them.pause(0.5)
            call.them.say(3, loudness: 0.3)
            call.you.pause(3.5)
            recognizer.holdPieces()
            try await call.start()
            call.play(through: 3.5)
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            let drain = call.meetings.drainAtQuit()
            recognizer.releasePieces()
            await drain?.value
            call.meetings.endAtQuit()
            await stopping.value
            #expect(call.heard == ["welcome to awaz"])
            #expect(call.meetings.phase == .idle)
        }
    }

    // ADR 0017 D1
    @Test func aYouPhraseOlderThanAnOpenCallPhraseIsHeardFirst() async throws {
        let order = HeardOrder()
        let recognizer = FakeRecognizer(takes: ["hello there"]) { order.add(Self.heard($0)) }
        let engine = LoadingEngine(recognizer)
        try await withCall(recognizer: recognizer, pieces: engine) { call in
            call.you.pause(0.5)
            call.you.say(1.5, loudness: 0.2)
            call.you.pause(14)
            call.them.pause(1)
            call.them.say(15, loudness: 0.3)
            try await call.start()
            call.play(through: 16)
            try #require(
                await eventually { engine.refusals > 0 && call.meetings.unheard > 16 },
                "both tracks' phrases wait for the engine")
            engine.load()
            #expect(await eventually { order.all.count >= 2 })
            #expect(order.all.first == "yes I hear you")
        }
    }

    // ADR 0002 D187
    @Test func aPhraseACutLeftNoAudioOfIsNeverSentToTheEngine() async throws {
        try await withCall { call in
            let recognizer = call.rig.recognizer
            call.them.pause(17)
            call.you.pause(0.5)
            call.you.say(16, loudness: 0.2)
            call.you.pause(0.5)
            try await call.start()
            call.play(through: 17)
            try #require(await eventually { call.lines.count == 1 })
            let before = recognizer.piecesHeard
            call.host.now = 1
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
            call.rig.key.release(at: 1)
            try #require(await eventually { call.rig.storedTakes() == 1 })
            await call.meetings.stop()
            #expect(recognizer.piecesHeard == before)
            #expect(call.lines.count == 1)
        }
    }

    // ADR 0003 D194
    @Test func aPhraseTheEngineFailsOnLeavesNoLevelBehind() async throws {
        let engine = BrokenEngine()
        try await withCall(pieces: engine) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2)
            call.you.pause(4.5)
            try await call.start()
            call.play(through: 4.5)
            try #require(await eventually { engine.calls == 1 && !call.meetings.hasWindowDue })
            #expect(call.lines.isEmpty)
            #expect(call.meetings.levelsHeld == 0)
        }
    }
}
