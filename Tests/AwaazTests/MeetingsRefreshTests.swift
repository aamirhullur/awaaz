import AwaazCore
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D424
@MainActor @Suite struct MeetingsRefreshTests {
    private func withMeetings(
        _ body: (MeetingsModel, TakeStore) async throws -> Void
    ) async throws {
        try await MeetingsModelTests().withMeetings { model, store, _ in
            try await body(model, store)
        }
    }

    private func live(in store: TakeStore) throws -> UUID {
        let meeting = MeetingRecord(
            startedAt: MeetingsModelTests.now, appName: "FaceTime", locale: "en_US")
        try store.createMeeting(meeting)
        return meeting.id
    }

    private func say(
        _ text: String, at start: Double, on track: MeetingLineRecord.Track = .call,
        in meeting: UUID, _ store: TakeStore
    ) throws -> Int64 {
        try store.appendLine(
            to: meeting, track: track, start: start, end: start + 4, heard: text.lowercased(),
            text: text)
    }

    private func expectWhatAFreshPageReads(
        _ model: MeetingsModel, in store: TakeStore, _ step: Comment,
        at location: SourceLocation = #_sourceLocation
    ) {
        let fresh = MeetingsModel(center: NotificationCenter())
        fresh.store = store
        if let open = model.openID { fresh.open(open) }
        #expect(model.rows == fresh.rows, step, sourceLocation: location)
        #expect(model.sections == fresh.sections, step, sourceLocation: location)
        #expect(model.hasOlder == fresh.hasOlder, step, sourceLocation: location)
        #expect(model.conversation == fresh.conversation, step, sourceLocation: location)
        #expect(model.error == nil, step, sourceLocation: location)
    }

    // ADR 0011 D367
    @Test func aRefreshShowsWhateverChangedInTheStore() async throws {
        try await withMeetings { model, store in
            let live = try live(in: store)
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a call that began")
            model.open(live)
            let first = try say("The beta ships on Monday.", at: 0, in: live, store)
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a first line")
            for index in 1..<5 {
                _ = try say("Point \(index).", at: Double(index * 10), in: live, store)
            }
            let late = try say("Right.", at: 5, on: .you, in: live, store)
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a burst with a late line")
            #expect(model.conversation?.transcript.lines.map(\.id)[1] == late)
            #expect(model.rows.first?.preview == "Point 4.")

            let one = MeetingSpeakerRecord(label: 1)
            try store.keepLiveSpeakers(
                of: live, reading: 1, speakers: [one], lines: [first: one.id])
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a live speaker")
            #expect(model.conversation?.turns.first?.speaker == "Speaker 1")

            _ = try store.titleUntitledMeeting(id: live, "Beta plan")
            _ = try store.titleUntitledMeeting(id: E2EFixture.unsortedMeetingID, "Dinner")
            let named = try #require(try store.meeting(id: E2EFixture.namedMeetingID))
            let voice = try #require(named.speakers.first { $0.name == nil })
            try store.renameSpeaker(id: voice.id, to: "Juno")
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "titles and a name given elsewhere")
            #expect(model.rows.contains { $0.people.contains("Juno") })
            #expect(model.rows.contains { $0.title == "Dinner" })

            let kept = try #require(named.speakers.first { $0.name == "Priya" })
            let merged = named.speakers.filter { $0.id != voice.id }
            try store.replaceSpeakers(
                of: named.meeting.id, with: merged,
                lines: SpeakerNames(named).lines.mapValues { $0 == voice.id ? kept.id : $0 })
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "two voices made one elsewhere")
            #expect(!model.rows.contains { $0.people.contains("Juno") })

            try store.endMeeting(
                id: live, at: MeetingsModelTests.now.addingTimeInterval(90), state: .sorting)
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a call that ended")
            #expect(!model.canRenameOpen)

            let final = [
                MeetingSpeakerRecord(label: 1, name: "Wren", nameSource: .meet),
                MeetingSpeakerRecord(label: 2),
            ]
            let lines = try #require(try store.meeting(id: live)).lines.filter { $0.track == .call }
            try store.completeSpeakerSorting(
                of: live, speakers: final,
                lines: Dictionary(
                    uniqueKeysWithValues: lines.enumerated().map {
                        ($0.element.id, final[$0.offset % 2].id)
                    }))
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "every speaker replaced at the end")
            #expect(model.rows.first?.people == ["Wren", "Speaker 2"])
            #expect(model.conversation?.turns.contains { $0.speaker == "Wren" } == true)
            #expect(model.canRenameOpen)

            try store.deleteMeeting(id: E2EFixture.unsortedMeetingID)
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "a delete elsewhere")
            #expect(!model.rows.contains { $0.id == E2EFixture.unsortedMeetingID })
            #expect(model.openID == live)

            try store.deleteMeetings(startedBefore: .distantFuture)
            await model.refresh()
            #expect(model.openID == nil, "the open meeting was pruned")
            expectWhatAFreshPageReads(model, in: store, "everything pruned")
            #expect(!model.hasMeetings)
        }
    }

    @Test func aRefreshWaitsForABusyStoreOffTheMainThread() async throws {
        try await withMeetings { model, store in
            let live = try live(in: store)
            model.open(live)
            _ = try say("The beta ships on Monday.", at: 0, in: live, store)
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            let refreshing = Task { await model.refresh() }
            for _ in 0..<20 { await Task.yield() }
            #expect(model.conversation?.turns.isEmpty == true)
            write.release()
            await refreshing.value
            #expect(await write.failure() == nil)
            #expect(model.conversation?.turns.count == 1)
            expectWhatAFreshPageReads(model, in: store, "the line stored before the wait")
        }
    }

    @Test func aRefreshThatStartedBeforeTheMeetingWasLeftNeverBringsItBack() async throws {
        try await withMeetings { model, store in
            model.open(E2EFixture.namedMeetingID)
            let write = QuitTests.HeldWrite(in: store)
            await write.started()
            let refreshing = Task { await model.refresh() }
            for _ in 0..<20 { await Task.yield() }
            model.close()
            write.release()
            await refreshing.value
            #expect(await write.failure() == nil)
            #expect(model.openID == nil)
            #expect(model.conversation == nil)
            expectWhatAFreshPageReads(model, in: store, "the list")
        }
    }

    @Test func aClickReadsOnlyTheMeetingItOpens() async throws {
        try await withMeetings { model, store in
            let rows = model.rows
            _ = try live(in: store)
            model.open(E2EFixture.namedMeetingID)
            #expect(model.conversation?.turns.count == 7)
            #expect(model.rows == rows, "the list is read by the page's refresh, not the click")
            await model.refresh()
            expectWhatAFreshPageReads(model, in: store, "after the refresh")

            try store.deleteMeeting(id: E2EFixture.unsortedMeetingID)
            model.open(E2EFixture.unsortedMeetingID)
            #expect(model.openID == nil)
            expectWhatAFreshPageReads(model, in: store, "a click on a meeting that is gone")
        }
    }

    // ADR 0011 D364
    @Test func theFirstListIsReadBeforeThePageGetsTheStore() async throws {
        try await withMeetings { _, store in
            let model = MeetingsModel(center: NotificationCenter())
            await model.take(store)
            #expect(model.store === store)
            #expect(model.rows.count == 3)
            expectWhatAFreshPageReads(model, in: store, "the first list")
        }
    }

    // ADR 0011 D364
    @Test func theLastRowBringsTheNextTwoHundredOnce() async throws {
        try await withMeetings { model, store in
            for index in 0..<MeetingsModel.limit * 2 {
                try store.createMeeting(
                    MeetingRecord(
                        startedAt: MeetingsModelTests.now.addingTimeInterval(Double(-index * 60)),
                        state: .ready, locale: "en_US"))
            }
            model.reload()
            #expect(model.rows.count == MeetingsModel.limit)
            #expect(model.hasOlder)
            model.loadOlder()
            model.loadOlder()
            #expect(await eventually { model.rows.count == MeetingsModel.limit * 2 })
            #expect(model.hasOlder)
            model.loadOlder()
            #expect(await eventually { !model.hasOlder })
            let ids = try store.meetings(limit: 1000).map(\.meeting.id)
            #expect(model.rows.map(\.id) == ids)
            #expect(ids.count == MeetingsModel.limit * 2 + 3)
        }
    }
}
