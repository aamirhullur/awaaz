import AwaazCore
import AwaazSpeakers
import AwaazTestSupport
import Dispatch
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0016 D14
@MainActor @Suite struct MeetingSpeakersTests {
    private func threeCallLines(_ call: FakeCall) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.4)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.25)
        call.them.pause(3)
        call.you.pause(3)
        call.you.say(1.5, loudness: 0.2)
        call.you.pause(10)
    }

    private func speakers(_ call: FakeCall) -> [String] {
        call.transcript.map { MeetingConversation($0).turns.map(\.speaker) } ?? []
    }

    private func withSorting(
        _ voices: FakeVoices?, _ body: (FakeCall) async throws -> Void
    ) async throws {
        try await MeetingCoordinatorTests().withCall(voices: { voices }, body)
    }

    // ADR 0016 D16
    @Test func aCallEndsWithItsLinesSortedIntoSpeakers() async throws {
        let voices = FakeVoices(speakers: [1, 0, 1])
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            #expect(call.transcript?.speakers.isEmpty == true, "voices are sorted once, at the end")
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.speakers.map(\.label) == [1, 2])
            #expect(transcript.speakers.allSatisfy { $0.name == nil && $0.nameSource == nil })
            let label = Dictionary(
                uniqueKeysWithValues: transcript.speakers.map { ($0.id, $0.label) })
            #expect(transcript.lines.map(\.track) == [.call, .you, .call, .call])
            #expect(transcript.lines.map { $0.speakerID.flatMap { label[$0] } } == [1, nil, 2, 1])
            #expect(speakers(call) == ["Speaker 1", "You", "Speaker 2", "Speaker 1"])
            let calls = transcript.lines.filter { $0.track == .call }
            #expect(voices.added.map(\.start) == calls.map(\.start), "each call piece fed once")
            #expect(voices.log == ["added", "added", "added"])
            #expect(voices.finishes == 1)
            let files = MeetingCoordinatorTests.files(in: call.rig.store.directory)
            #expect(files.allSatisfy { $0.hasPrefix("awaaz.sqlite") }, "no audio: \(files)")
        }
    }

    // ADR 0016 D15
    @Test func aLineNoVoiceCoversStaysUnsorted() async throws {
        let voices = FakeVoices(speakers: [0, nil, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { voices.added.count == 3 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.map(\.label) == [1])
            #expect(speakers(call) == ["Speaker 1", "You", "Them", "Speaker 1"])
        }
    }

    // ADR 0016 D16
    @Test func theMeetingIsSortingUntilItsVoicesAreSorted() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            voices.holdFinish()
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let page = MeetingsModel(center: NotificationCenter())
            page.store = call.rig.store
            page.open(try #require(call.transcript?.meeting.id))
            await page.reloadTask?.value
            #expect(page.openRow?.state == .recording)
            let following = Task { await page.follow(call.meetings) }
            defer { following.cancel() }
            let stopping = Task { await call.meetings.stop() }
            defer { voices.releaseFinish() }
            try #require(await eventually { voices.finishWaits })
            #expect(call.transcript?.meeting.state == .sorting)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(call.meetings.phase != .idle)
            #expect(speakers(call) == ["Them", "You", "Them"])
            #expect(!(await call.meetings.start(app: FakeCall.app, name: "Call")))
            #expect(await eventually { page.openRow?.state == .sorting })
            #expect(!page.canRenameOpen, "no name can be given while the voices are sorted")
            page.rename(.them, to: "Mum", undo: UndoManager())
            #expect(call.transcript?.speakers.isEmpty == true)
            voices.releaseFinish()
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(speakers(call) == ["Speaker 1", "You", "Speaker 2", "Speaker 1"])
            #expect(await eventually { page.openRow?.state == .ready && page.canRenameOpen })
        }
    }

    // ADR 0016 D16
    @Test func aNameGivenOnceSortedStays() async throws {
        let voices = FakeVoices(speakers: [1, 0, 1])
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { voices.added.count == 3 })
            await call.meetings.stop()
            let first = try #require(call.transcript?.speakers.first { $0.label == 1 })
            let page = MeetingsModel(center: NotificationCenter())
            page.store = call.rig.store
            page.open(try #require(call.transcript?.meeting.id))
            await page.reloadTask?.value
            try #require(page.canRenameOpen)
            page.rename(.speaker(first.id), to: "Priya", undo: UndoManager())
            #expect(speakers(call) == ["Priya", "You", "Speaker 2", "Priya"])
            await call.meetings.stop()
            call.meetings.endAtQuit()
            let relaunched = MeetingCoordinator(
                takes: call.rig.coordinator, settings: call.rig.coordinator.settings)
            await relaunched.open(call.rig.store)
            #expect(voices.finishes == 1, "a ready meeting is never sorted again")
            #expect(call.transcript?.meeting.state == .ready)
            #expect(speakers(call) == ["Priya", "You", "Speaker 2", "Priya"])
        }
    }

    // ADR 0016 D17
    @Test func dictationWhileTheVoicesAreSortedNeverWaits() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            voices.holdFinish()
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { voices.added.count == 3 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { voices.finishWaits })
            #expect(call.rig.coordinator.recognizerHolder == .nobody)
            call.rig.key.press(at: 0)
            #expect(await eventually { call.rig.recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            #expect(await eventually { call.rig.storedTakes() == 1 })
            #expect(voices.finishWaits, "the take ran while the voices were still being sorted")
            voices.releaseFinish()
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(try call.rig.store.takes(limit: 1).first?.rawText == "hello there")
        }
    }

    @Test(arguments: [false, true])
    func dictationPastesWhileSpeakerWorkIsHeld(warmed: Bool) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            if warmed {
                call.play(through: 4)
                try #require(await eventually { voices.added.count == 1 })
            }
            voices.holdAdds()
            defer { voices.releaseAdds() }
            call.play(through: warmed ? 8.5 : 4)
            try #require(await eventually { voices.adding == 1 })
            call.rig.key.press(at: 0)
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(2)
            _ = await eventually {
                call.rig.recognizer.sessionsStarted == 1 || clock.now >= deadline
            }
            #expect(call.rig.recognizer.sessionsStarted == 1)
            call.rig.key.release(at: 1)
            _ = await eventually {
                call.rig.pastes.strokes == 1 || clock.now >= deadline
            }
            #expect(call.rig.pastes.strokes == 1)
            #expect(voices.adding == 1)
            voices.releaseAdds()
            #expect(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 14.5)
            await call.meetings.stop()
            #expect(call.lines.filter { $0.track == .call }.count == 3)
        }
    }

    @Test(arguments: [false, true])
    func stuckWorkerTimesOutWithoutHoldingTheMeeting(holdFinish: Bool) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            if holdFinish { voices.holdFinish() } else { voices.holdAdds() }
            defer {
                voices.releaseAdds()
                voices.releaseFinish()
            }
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 })
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually {
                    (holdFinish ? voices.finishWaits : voices.adding == 1)
                        && call.rig.clock.sleeping == 1
                })
            #expect(call.transcript?.meeting.state == .sorting)
            await call.rig.clock.advance(by: SpeakerWorker.finishBudget)
            try #require(await eventually { call.meetings.phase == .idle })
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.lines.count == 4)
            #expect(speakers(call) == ["Them", "You", "Them"])

            let page = MeetingsModel(center: NotificationCenter())
            page.store = call.rig.store
            page.open(try #require(call.transcript?.meeting.id))
            await page.reloadTask?.value
            page.rename(.them, to: "Priya", undo: nil)
            await page.reloadTask?.value
            let renamed = try #require(call.transcript)
            #expect(renamed.speakers.map(\.name) == ["Priya"])

            try #require(await call.meetings.start(app: FakeCall.app, name: "Next call"))
            let next = try #require(call.meetings.recording?.id)
            #expect(next != renamed.meeting.id)
            voices.releaseAdds()
            voices.releaseFinish()
            #expect(await eventually { holdFinish ? voices.finishes == 1 : voices.adding == 0 })
            await call.meetings.stop()
            #expect(call.transcript == renamed)
            #expect(try call.rig.store.meeting(id: next)?.meeting.state == .ready)
            #expect(voices.finishes == (holdFinish ? 1 : 0))
        }
    }

    @Test func speakerBacklogCostsNoTranscriptLines() async throws {
        let voices = FakeVoices()
        try await withSorting(voices) { call in
            let count = SpeakerWorker.pendingPieces + 2
            for _ in 0..<count {
                call.them.say(2, loudness: 0.3)
                call.them.pause(2)
            }
            voices.holdAdds()
            defer { voices.releaseAdds() }
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { voices.adding == 1 })
            call.play(through: Double(count * 4))
            try #require(await eventually { call.lines.count == count })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.lines.count == count)
            #expect(call.transcript?.speakers.isEmpty == true)
            voices.releaseAdds()
            #expect(await eventually { voices.adding == 0 })
            #expect(voices.added.isEmpty)
            #expect(voices.finishes == 0)
        }
    }

    @Test func withoutSpeakerModelsTheCallLinesStayUnsorted() async throws {
        try await withSorting(nil) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 4 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(speakers(call) == ["Them", "You", "Them"])
        }
    }

    // ADR 0016 D18
    @Test(arguments: [(true, false, ["failed"]), (false, true, ["added", "added", "added"])])
    func aPassThatFailsLeavesTheLinesUnsortedAndTheMeetingReady(
        addFails: Bool, finishFails: Bool, log: [String]
    ) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0], addFails: addFails, finishFails: finishFails)
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 4 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines.map(\.heard).count == 4, "no line lost")
            #expect(speakers(call) == ["Them", "You", "Them"])
            #expect(voices.log == log, "a failed pass is not fed again")
            #expect(voices.finishes == (addFails ? 0 : 1))
        }
    }

    // ADR 0017 D14
    @Test func anOpenPageDoesNotDelayDictationDuringAssignment() async throws {
        try await withHeldAssignment { call, gate in
            let page = MeetingsModel(center: NotificationCenter())
            page.store = call.rig.store
            page.open(try #require(call.meeting))
            call.rig.key.press(at: 0)
            #expect(await eventually { call.rig.recognizer.sessionsStarted == 1 })
            #expect(gate.holding)
            gate.release()
            call.rig.key.release(at: 1)
            #expect(await eventually { call.rig.storedTakes() == 1 })
        }
    }

    @Test func quitWhileAssignmentsArePendingLeavesSortingForRecovery() async throws {
        try await withHeldAssignment { call, gate in
            call.meetings.endAtQuit()
            gate.release()
        } afterStop: { call in
            #expect(call.transcript?.meeting.state == .sorting)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines.count == 4)
            await call.meetings.open(call.rig.store)
            #expect(call.transcript?.meeting.state == .interrupted)
        }
    }

    private func withHeldAssignment(
        _ body: (FakeCall, AssignmentGate) async throws -> Void,
        afterStop: (FakeCall) async throws -> Void = { _ in }
    ) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        let gate = AssignmentGate()
        try await withSorting(voices) { call in
            try await call.rig.store.queue.write { db in
                db.add(
                    function: DatabaseFunction("hold_assignment", argumentCount: 0) { _ in
                        gate.hold()
                        return nil
                    })
                try db.execute(
                    sql: """
                        CREATE TRIGGER hold_speaker_write BEFORE INSERT ON meeting_speakers
                        BEGIN SELECT hold_assignment(); END
                        """)
            }
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let stopping = Task { await call.meetings.stop() }
            defer { gate.release() }
            try #require(await eventually { gate.holding })
            try await body(call, gate)
            await stopping.value
            try await afterStop(call)
        }
    }

    @Test(arguments: [false, true])
    func finishingAfterCutoffOrQuitDoesNotPublish(quit: Bool) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            voices.holdFinish()
            defer { voices.releaseFinish() }
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { voices.finishWaits && call.rig.clock.sleeping == 1 })
            if quit {
                call.meetings.endAtQuit()
            } else {
                call.rig.clock.advanceWithoutWaking(by: SpeakerWorker.finishBudget + .seconds(1))
            }
            voices.releaseFinish()
            await stopping.value
            #expect(call.transcript?.meeting.state == (quit ? .sorting : .ready))
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines.count == 4)
            if quit {
                await call.meetings.open(call.rig.store)
                #expect(call.transcript?.meeting.state == .interrupted)
            }
        }
    }

    @Test func failedAssignmentFallsBackToReadyWithEveryLine() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            try await call.rig.store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE TRIGGER reject_speakers BEFORE INSERT ON meeting_speakers
                        BEGIN SELECT RAISE(ABORT, 'test speaker write'); END
                        """)
            }
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let lines = call.lines
            await call.meetings.stop()
            #expect(voices.finishes == 1)
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines == lines)
        }
    }

    @Test func quitLeavesTheCallLinesUnsortedAndTheMeetingInterrupted() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 8)
            #expect(await eventually { voices.added.count == 2 })
            call.meetings.endAtQuit()
            #expect(await eventually { !call.callTrack.isRunning && !call.youTrack.isRunning })
            #expect(call.meetings.phase == .idle)
            #expect(call.transcript?.meeting.state == .interrupted)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(speakers(call).first == "Them")
            #expect(voices.finishes == 0)
        }
    }

    // ADR 0016 D15
    @Test func voicesAreLabelledInTheOrderTheirLinesBegin() throws {
        func line(
            _ id: Int64, _ track: MeetingLineRecord.Track, _ start: Double, _ end: Double
        )
            -> MeetingLineRecord
        {
            MeetingLineRecord(
                id: id, track: track, start: start, end: end, heard: "", text: "", words: [])
        }
        let lines = [
            line(1, .call, 0, 2), line(2, .you, 2, 3), line(3, .call, 3, 5), line(4, .call, 6, 7),
            line(5, .call, 8, 9),
        ]
        let sorting = SpeakerSorting(
            spans: [
                SpeakerSpan(start: 0, end: 2.5, speaker: 0),
                SpeakerSpan(start: 2, end: 3, speaker: 1),
                SpeakerSpan(start: 3, end: 5, speaker: 2),
                SpeakerSpan(start: 8, end: 9, speaker: 0),
                SpeakerSpan(start: 10, end: 12, speaker: 3),
            ],
            speech: [3.5, 1, 2, 2], centroids: [[], [], [], []])
        let assigned = SpeakerAssignment(lines, by: sorting)
        #expect(assigned.speakers.map(\.label) == [1, 2])
        #expect(Set(assigned.speakers.map(\.id)).count == 2)
        let label = Dictionary(uniqueKeysWithValues: assigned.speakers.map { ($0.id, $0.label) })
        #expect(assigned.lines.mapValues { label[$0] } == [1: 1, 3: 2, 5: 1])
    }
}

private nonisolated final class AssignmentGate: Sendable {
    private let waiting = Mutex(false)
    private let resume = DispatchSemaphore(value: 0)
    private let used = Mutex(false)

    var holding: Bool { waiting.withLock { $0 } }

    func hold() {
        let first = used.withLock { used in
            defer { used = true }
            return !used
        }
        guard first else { return }
        waiting.withLock { $0 = true }
        _ = resume.wait(timeout: .now() + 4)
        waiting.withLock { $0 = false }
    }

    func release() { resume.signal() }
}
