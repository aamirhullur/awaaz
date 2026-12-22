import AwaazCore
import AwaazSpeakers
import AwaazTestSupport
import Dispatch
import Foundation
import GRDB
import OSLog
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
        call.transcript.map { transcript in
            MeetingConversation(transcript).turns.flatMap { turn in
                turn.lines.map { _ in turn.speaker }
            }
        } ?? []
    }

    // ADR 0016 D29
    private func logged(_ meeting: UUID?, _ why: String, since: Date) async -> Bool {
        guard let meeting else { return false }
        let log = OwnLog(since: since)
        let line = "meeting \(meeting.uuidString) call lines not sorted into speakers: \(why)"
        return await eventually { await log.has(line) }
    }

    private func withSorting(
        _ voices: FakeVoices?, _ body: (FakeCall) async throws -> Void
    ) async throws {
        try await MeetingCoordinatorTests().withCall(
            voices: { voices?.startUp() }, releaseHolds: { voices?.releaseHolds() }, body)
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
            #expect(page.openRow?.state == .recording)
            let following = Task { await page.follow(call.meetings) }
            defer { following.cancel() }
            let stopping = Task { await call.meetings.stop() }
            defer { voices.releaseFinish() }
            try #require(await eventually { voices.finishWaits })
            #expect(call.transcript?.meeting.state == .sorting)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(call.meetings.phase != .idle)
            #expect(speakers(call) == ["Them", "You", "Them", "Them"])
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
            try #require(page.canRenameOpen)
            page.rename(.speaker(first.id), to: "Priya", undo: UndoManager())
            #expect(speakers(call) == ["Priya", "You", "Speaker 2", "Priya"])
            await call.meetings.stop()
            call.meetings.endAtQuit()
            let relaunched = MeetingCoordinator(
                takes: call.rig.coordinator, settings: call.rig.coordinator.settings)
            call.rig.wait(for: Leftovers(relaunched))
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
            #expect(call.rig.coordinator.line.recognizerHolder == .nobody)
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
            try #require(await eventually { call.rig.recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(await eventually { call.rig.pastes.strokes == 1 })
            #expect(voices.adding == 1)
            voices.releaseAdds()
            #expect(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 14.5)
            await call.meetings.stop()
            #expect(call.lines.filter { $0.track == .call }.count == 3)
        }
    }

    // ADR 0016 D17
    @Test func dictationPastesWhileSpeakerStartupIsHeld() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            threeCallLines(call)
            voices.holdStartup()
            defer { voices.releaseStartup() }
            try await call.start()
            try #require(
                await eventually { voices.startingUp == 1 || voices.mainThreadStartups > 0 })
            try #require(voices.mainThreadStartups == 0, "speaker startup ran on the main thread")
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.recognizer.sessionsStarted == 1 })
            call.rig.key.release(at: 1)
            try #require(await eventually { call.rig.pastes.strokes == 1 })
            #expect(voices.startingUp == 1, "the paste came while speaker startup was held")
            #expect(voices.mainThreadStartups == 0, "the press made the speaker pass")
            voices.releaseStartup()
            #expect(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 14.5)
            await call.meetings.stop()
            #expect(call.lines.filter { $0.track == .call }.count == 3)
            #expect(voices.added.count == 3, "the held startup cost no call piece")
            #expect(voices.startUps == 1, "the press made no other speaker pass")
        }
    }

    // ADR 0016 D16
    @Test(arguments: [false, true])
    func stuckWorkerTimesOutWithoutHoldingTheMeeting(holdFinish: Bool) async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        let since = Date()
        try await withSorting(voices) { call in
            let recognizer = call.rig.recognizer
            let clock = call.rig.clock
            let tick = Duration(secondsComponent: 0, attosecondsComponent: 1)
            threeCallLines(call)
            if holdFinish { voices.holdFinish() } else { voices.holdAdds() }
            defer {
                recognizer.releasePieces()
                voices.releaseAdds()
                voices.releaseFinish()
            }
            try await call.start()
            let recording = try #require(call.meetings.recording)
            call.play(through: 9)
            try #require(await eventually { recognizer.piecesHeard == 3 })
            recognizer.holdPieces()
            call.play(through: 14.5)
            try #require(await eventually { recognizer.piecesInEngine == 1 })
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually {
                    call.meetings.phase == .stopping(recording) && clock.sleeping == 0
                })
            await clock.advance(by: .seconds(3))
            recognizer.releasePieces()
            try #require(
                await eventually {
                    call.meetings.phase == .sorting(recording)
                        && (holdFinish ? voices.finishWaits : voices.adding == 1)
                        && clock.sleeping == 1
                })
            #expect(call.lines.count == 4, "the drain stored the held line")
            #expect(call.transcript?.meeting.state == .sorting)
            await clock.advance(by: .seconds(5) - tick)
            #expect(clock.sleeping == 1, "the cutoff is not due before 5 s after the drain")
            #expect(call.meetings.phase == .sorting(recording))
            #expect(call.transcript?.meeting.state == .sorting)
            await clock.advance(by: tick)
            try #require(clock.sleeping == 0, "the cutoff falls 5 s after the drain")
            try #require(await eventually { call.meetings.phase == .idle })
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.lines.count == 4)
            #expect(speakers(call) == ["Them", "You", "Them", "Them"])
            #expect(await logged(recording.id, "the sorting deadline passed", since: since))

            let page = MeetingsModel(center: NotificationCenter())
            page.store = call.rig.store
            page.open(try #require(call.transcript?.meeting.id))
            page.rename(.them, to: "Priya", undo: nil)
            let renamed = try #require(call.transcript)
            #expect(renamed.speakers.map(\.name) == ["Priya"])

            call.them.pause(1)
            call.them.say(2, loudness: 0.5)
            call.them.pause(2.5)
            try #require(await call.meetings.start(app: FakeCall.app, name: "Next call"))
            let next = try #require(call.meetings.recording?.id)
            #expect(next != renamed.meeting.id)
            call.play(through: 20)
            try #require(
                await eventually { (try? call.rig.store.meeting(id: next)?.lines.count) == 1 })
            let nextBeforeRelease = try #require(try call.rig.store.meeting(id: next))
            #expect(nextBeforeRelease.lines.map(\.heard) == ["this is dictation"])
            try #require(await eventually { voices.cancellations == 1 })
            voices.releaseAdds()
            voices.releaseFinish()
            try #require(await eventually { !call.meetings.hasRunningSpeakerWorker })
            #expect(call.transcript == renamed)
            #expect(try call.rig.store.meeting(id: next) == nextBeforeRelease)
            await call.meetings.stop()
            #expect(
                await logged(
                    next, "the last meeting's speaker pass was still running when this one began",
                    since: since))
            let nextAfterStop = try #require(try call.rig.store.meeting(id: next))
            #expect(nextAfterStop.meeting.state == .ready)
            #expect(nextAfterStop.lines == nextBeforeRelease.lines)
            #expect(nextAfterStop.speakers == nextBeforeRelease.speakers)
            #expect(voices.finishes == (holdFinish ? 1 : 0))
        }
    }

    // ADR 0011 D423
    @Test func theCalendarsTitleIsSaidUntilTheVoicesAreSorted() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        let calendar = FakeCalendar(access: .granted, events: MeetingCalendarTests.around)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar
        ) { call in
            threeCallLines(call)
            voices.holdFinish()
            defer { voices.releaseFinish() }
            try await call.start()
            let recording = try #require(call.meetings.recording)
            try #require(await eventually { call.meetings.eventTitle != nil })
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let stopping = Task { await call.meetings.stop() }
            try #require(
                await eventually {
                    call.meetings.phase == .sorting(recording) && voices.finishWaits
                })
            #expect(call.meetings.eventTitle == MeetingCalendarTests.title)
            voices.releaseFinish()
            await stopping.value
            #expect(call.meetings.phase == .idle)
            #expect(call.meetings.eventTitle == nil)
        }
    }

    @Test func aBlockedCancellationHandlerCannotHoldStop() async throws {
        let gate = MeetingGate()
        let voices = FakeVoices(speakers: [0, 1, 0], onCancel: { gate.hold() })
        try await withSorting(voices) { call in
            threeCallLines(call)
            voices.holdFinish()
            defer {
                gate.release()
                voices.releaseFinish()
            }
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { voices.finishWaits && call.rig.clock.sleeping == 1 })
            await call.rig.clock.advance(by: SpeakerWorker.finishBudget)
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.lines.count == 4)
            #expect(await call.meetings.start(app: FakeCall.app, name: "Next call"))
            #expect(await eventually { gate.started })
            #expect(gate.holding)
            #expect(voices.finishWaits)
        }
    }

    @Test func rejectedSortingWriteFallsBackToReadyWithEveryLine() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            let reject = Mutex(true)
            try await call.rig.store.queue.write { db in
                db.add(
                    function: DatabaseFunction("reject_sorting", argumentCount: 0) { _ in
                        reject.withLock { first in
                            defer { first = false }
                            return first
                        }
                    })
                try db.execute(
                    sql: """
                        CREATE TRIGGER reject_sorting_once BEFORE UPDATE OF state ON meetings
                        WHEN NEW.state = 'sorting' AND reject_sorting()
                        BEGIN SELECT RAISE(ABORT, 'test sorting write'); END
                        """)
            }
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let lines = call.lines
            await call.meetings.stop()
            #expect(!reject.withLock { $0 })
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines == lines)
        }
    }

    @Test func theSortingWriteConsumesTheOriginalDeadline() async throws {
        let gate = MeetingGate()
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await withSorting(voices) { call in
            try await call.rig.store.queue.write { db in
                db.add(
                    function: DatabaseFunction("hold_sorting", argumentCount: 0) { _ in
                        gate.hold()
                        return nil
                    })
                try db.execute(
                    sql: """
                        CREATE TRIGGER hold_sorting_write BEFORE UPDATE OF state ON meetings
                        WHEN NEW.state = 'sorting'
                        BEGIN SELECT hold_sorting(); END
                        """)
            }
            threeCallLines(call)
            voices.holdFinish()
            defer {
                gate.release()
                voices.releaseFinish()
            }
            try await call.start()
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 && voices.added.count == 3 })
            let lines = call.lines
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { gate.holding })
            call.rig.clock.advanceWithoutWaking(by: SpeakerWorker.finishBudget + .seconds(1))
            gate.release()
            try #require(
                await eventually {
                    call.meetings.phase == .idle || call.rig.clock.sleeping > 0
                })
            #expect(call.meetings.phase == .idle)
            voices.releaseFinish()
            await stopping.value
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines == lines)
        }
    }

    // ADR 0016 D21
    @Test func aBacklogOfHeardPiecesIsStillSorted() async throws {
        let count = 12
        let voices = FakeVoices(speakers: Array(repeating: 0, count: count))
        try await withSorting(voices) { call in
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
            voices.releaseAdds()
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.lines.count == count)
            #expect(
                voices.added.map(\.start) == transcript.lines.map(\.start),
                "every heard piece fed once, in order")
            #expect(voices.cancellations == 0)
            #expect(transcript.speakers.map(\.label) == [1])
            #expect(transcript.lines.allSatisfy { $0.speakerID != nil })
        }
    }

    @Test func withoutSpeakerModelsTheCallLinesStayUnsorted() async throws {
        let since = Date()
        try await withSorting(nil) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 4 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(speakers(call) == ["Them", "You", "Them", "Them"])
            #expect(
                await logged(
                    call.transcript?.meeting.id, "no speaker models in this build", since: since))
        }
    }

    // ADR 0016 D18
    @Test(arguments: [(true, false, ["failed"]), (false, true, ["added", "added", "added"])])
    func aPassThatFailsLeavesTheLinesUnsortedAndTheMeetingReady(
        addFails: Bool, finishFails: Bool, log: [String]
    ) async throws {
        let since = Date()
        let voices = FakeVoices(
            speakers: [0, 1, 0], failsAfter: addFails ? 0 : nil, finishFails: finishFails)
        try await withSorting(voices) { call in
            threeCallLines(call)
            try await call.start()
            call.play(through: 14.5)
            #expect(await eventually { call.lines.count == 4 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(call.transcript?.speakers.isEmpty == true)
            #expect(call.lines.map(\.heard).count == 4, "no line lost")
            #expect(speakers(call) == ["Them", "You", "Them", "Them"])
            #expect(voices.log == log, "a failed pass is not fed again")
            #expect(voices.finishes == (addFails ? 0 : 1))
            #expect(
                await logged(call.transcript?.meeting.id, "the speaker pass failed", since: since))
        }
    }

    // ADR 0017 D14
    @Test func quitDuringAssignmentCanCommitTheWholeMeeting() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        let gate = MeetingGate()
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
            call.meetings.endAtQuit()
            gate.release()
            await stopping.value

            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.speakers.count == 2)
            #expect(transcript.lines.count == 4)
            #expect(
                transcript.lines.filter { $0.track == .call }.allSatisfy { $0.speakerID != nil })
            await call.meetings.open(call.rig.store)
            #expect(call.transcript == transcript)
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

private nonisolated final class MeetingGate: Sendable {
    private let state = Mutex((started: false, holding: false))
    private let resume = DispatchSemaphore(value: 0)

    var holding: Bool { state.withLock { $0.holding } }
    var started: Bool { state.withLock { $0.started } }

    func hold() {
        let first = state.withLock { gate in
            guard !gate.started else { return false }
            gate.started = true
            gate.holding = true
            return true
        }
        guard first else { return }
        guard !onSwiftPool else {
            Issue.record("a held cancel would hold a thread of the Swift pool")
            state.withLock { $0.holding = false }
            return
        }
        if !resume.waitForRealWork() { Issue.record("a held sorting write was never released") }
        state.withLock { $0.holding = false }
    }

    func release() { resume.signal() }
}

extension MeetingsModel {
    fileprivate var openRow: MeetingListRow? {
        rows.first { $0.id == openID }
    }
}

// ADR 0016 D29
private actor OwnLog {
    static let readEvery = 100
    private var since: Date
    private var polls = 0

    init(since: Date) { self.since = since }

    func has(_ line: String) -> Bool {
        polls += 1
        guard polls % Self.readEvery == 1,
            let store = try? OSLogStore(scope: .currentProcessIdentifier),
            let entries = try? store.getEntries(
                at: store.position(date: since),
                matching: NSPredicate(format: "subsystem == %@", Logger.subsystem))
        else { return false }
        for entry in entries {
            since = entry.date
            if (entry as? OSLogEntryLog)?.composedMessage == line { return true }
        }
        return false
    }
}
