import AwaazStore
import Foundation
import Testing
import os

@testable import Awaaz

// ADR 0011 D402
@MainActor @Suite struct SpeakerSuggestionTests {
    final class Said {
        var lines: [String] = []
    }

    static let people = [
        "Cy", "Dee", "Zo\u{EB} \u{C5}ngstr\u{F6}m-\u{D8}vergaard", "Bo", "Ana", "Eli", "Fay", "Gil",
        "Hal", "Ivy",
        "Jo", "Kai \u{14C}tomo-Delacroix", "Liesl", "Mo", "Nell", "Oskar", "Pia", "Quill", "Rhea",
        "Maximiliana Theodora Castellanos-Wordsworth of the Platform Reliability Team",
    ]

    static func voiceprint(of person: Int, size: Int = 3) -> [Float] {
        (0..<size).map { $0 == person ? 1 : 0 }
    }

    static func voice(near person: Int, at distance: Double, size: Int = 3) -> [Float] {
        let cosine = 1 - distance
        return (0..<size).map { axis -> Float in
            if axis == person { return Float(cosine) }
            return axis == size - 1 ? Float((1 - cosine * cosine).squareRoot()) : 0
        }
    }

    static func learn(
        _ names: [String], size: Int = 3, from source: MeetingSpeakerRecord.NameSource = .person,
        in store: TakeStore
    ) throws {
        let speakers = names.enumerated().map { index, name in
            MeetingSpeakerRecord(
                label: index + 1, name: name, nameSource: source,
                voice: voiceprint(of: index, size: size), speech: 60)
        }
        try store.createMeeting(
            MeetingRecord(
                startedAt: MeetingsModelTests.now.addingTimeInterval(-90_000),
                endedAt: MeetingsModelTests.now.addingTimeInterval(-89_000), appName: "Zoom",
                state: .ready, locale: "en_US"),
            speakers: speakers)
    }

    static func call(
        _ speakers: [MeetingSpeakerRecord], state: MeetingRecord.State = .ready,
        in store: TakeStore
    ) throws -> UUID {
        let meeting = MeetingRecord(
            startedAt: MeetingsModelTests.now.addingTimeInterval(-600),
            endedAt: state == .recording ? nil : MeetingsModelTests.now.addingTimeInterval(-60),
            appName: "Zoom", state: state, locale: "en_US")
        try store.createMeeting(meeting, speakers: speakers)
        for (index, speaker) in speakers.enumerated() {
            try store.appendLine(
                to: meeting.id, track: .call, speakerID: speaker.id, start: Double(index * 10),
                end: Double(index * 10 + 9), heard: "we ship on monday", text: "We ship on Monday.")
        }
        return meeting.id
    }

    static func unnamed(
        _ label: Int, near person: Int, at distance: Double, speech: Double = 40
    )
        -> MeetingSpeakerRecord
    {
        MeetingSpeakerRecord(
            label: label, voice: voice(near: person, at: distance), speech: speech)
    }

    static func open(_ meeting: UUID, in model: MeetingsModel) async {
        model.open(meeting)
        await model.suggesting?.value
    }

    static func countReads(of model: MeetingsModel) -> OSAllocatedUnfairLock<Int> {
        let reads = OSAllocatedUnfairLock(initialState: 0)
        model.readVoiceprints = { store in
            reads.withLock { $0 += 1 }
            return try store.voiceprints()
        }
        return reads
    }

    func withOffers(
        _ body: (MeetingsModel, TakeStore, Said) async throws -> Void
    ) async throws {
        try await MeetingsModelTests().withMeetings(seeded: false) { model, store, _ in
            let said = Said()
            model.announce = { said.lines.append($0) }
            try await body(model, store, said)
        }
    }

    @Test func anUnsureVoiceIsOfferedTheNameItSoundsLike() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy", "Dee"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.35)
            let far = Self.unnamed(2, near: 1, at: 0.8)
            let quiet = Self.unnamed(3, near: 1, at: 0.05, speech: 10)
            let meeting = try Self.call([unsure, far, quiet], in: store)
            await Self.open(meeting, in: model)
            #expect(
                model.suggestions == [unsure.id: SuggestedName(name: "Cy", reason: .soundsLike)])
            #expect(model.suggestions[unsure.id]?.why == "This voice sounds like Cy.")
            #expect(model.conversation?.turns.first?.speaker == "Speaker 1")
        }
    }

    @Test func acceptingTheNameTeachesItsVoiceprintAndUndoTakesItBack() async throws {
        try await withOffers { model, store, said in
            try Self.learn(["Cy", "Dee"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.35)
            let meeting = try Self.call([unsure], in: store)
            await Self.open(meeting, in: model)
            let undo = UndoManager()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            model.accept(unsure.id, undo: undo)
            undo.endUndoGrouping()
            await model.suggesting?.value

            #expect(model.error == nil)
            let stored = try #require(try store.meeting(id: meeting)?.speakers.first)
            #expect(stored.name == "Cy")
            #expect(stored.nameSource == .person, "a name the person took is stored as typed")
            #expect(model.conversation?.turns.first?.speaker == "Cy")
            #expect(model.suggestions.isEmpty)
            #expect(said.lines == ["Speaker 1 named Cy"])
            #expect(
                try store.voiceprints().first { $0.name == "Cy" }?.speech == 100,
                "taking the offer teaches Cy's voiceprint this voice")

            undo.undo()
            await model.suggesting?.value
            #expect(model.conversation?.turns.first?.speaker == "Speaker 1")
            #expect(try store.voiceprints().first { $0.name == "Cy" }?.speech == 60)
            #expect(model.suggestions.mapValues(\.name) == [unsure.id: "Cy"])
        }
    }

    @Test func takingANameOnlyMeetTaughtRelearnsItFromTheTakenVoice() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], from: .meet, in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.35)
            let meeting = try Self.call([unsure], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [unsure.id: "Cy"])
            let undo = UndoManager()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            model.accept(unsure.id, undo: undo)
            undo.endUndoGrouping()

            let cy = try #require(try store.voiceprints().first { $0.name == "Cy" })
            #expect(cy.speech == 40, "the person's own naming replaces what Meet taught")
            let taken = try #require(unsure.voice)
            #expect(zip(cy.embedding, taken).allSatisfy { abs($0 - $1) < 1e-5 })

            undo.undo()
            #expect(try store.voiceprints().first { $0.name == "Cy" }?.speech == 60)
        }
    }

    @Test func theOfferAViewShowsTakesTheNameThroughTheModel() async throws {
        try await withOffers { model, store, said in
            try Self.learn(["Cy"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.3)
            let meeting = try Self.call([unsure], in: store)
            await Self.open(meeting, in: model)
            let accept = { (speaker: UUID) in model.accept(speaker, undo: nil) }
            #expect(
                SpeakerSuggestion(
                    for: .speaker(unsure.id), in: model.suggestions, canRename: false,
                    accept: accept) == nil)
            #expect(
                SpeakerSuggestion(
                    for: .them, in: model.suggestions, canRename: true, accept: accept) == nil)
            let offer = try #require(
                SpeakerSuggestion(
                    for: .speaker(unsure.id), in: model.suggestions,
                    canRename: model.canRenameOpen, accept: accept))
            #expect(offer.name == "Cy")

            offer.accept()

            let stored = try #require(try store.meeting(id: meeting)?.speakers.first)
            #expect(stored.name == "Cy")
            #expect(stored.nameSource == .person)
            #expect(said.lines == ["Speaker 1 named Cy"])
        }
    }

    @Test func twoVoicesThatSoundLikeOnePersonLoseTheOfferOnceOneTakesTheName() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let first = Self.unnamed(1, near: 0, at: 0.25)
            let second = Self.unnamed(2, near: 0, at: 0.4)
            let meeting = try Self.call([first, second], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [first.id: "Cy", second.id: "Cy"])

            model.accept(second.id, undo: nil)

            #expect(model.suggestions.isEmpty)
            await model.suggesting?.value
            #expect(model.suggestions.isEmpty)
            let speakers = try #require(try store.meeting(id: meeting)?.speakers)
            #expect(speakers.first { $0.id == first.id }?.name == nil)
            #expect(speakers.first { $0.id == second.id }?.name == "Cy")
        }
    }

    @Test func aVoiceANearerOneKeptFromTheNameIsOfferedItOnceThatOneIsRenamed() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let holder = MeetingSpeakerRecord(
                label: 1, name: "Cy", nameSource: .voiceprint,
                voice: [0.95, (1 - 0.95 * 0.95).squareRoot(), 0], speech: 40)
            let kept = MeetingSpeakerRecord(
                label: 2, voice: [0.85, -(1 - 0.85 * 0.85).squareRoot(), 0], speech: 40)
            let meeting = try Self.call([holder, kept], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.isEmpty, "within 0.20 of Cy, but the nearer voice has Cy")

            model.rename(.speaker(holder.id), to: "Bo", undo: nil)
            await model.suggesting?.value

            #expect(model.suggestions.mapValues(\.name) == [kept.id: "Cy"])
        }
    }

    @Test func typingAnotherNameReplacesTheOffer() async throws {
        try await withOffers { model, store, said in
            try Self.learn(["Cy"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.3)
            let meeting = try Self.call([unsure], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [unsure.id: "Cy"])

            model.rename(.speaker(unsure.id), to: "Bo", undo: nil)
            await model.suggesting?.value

            #expect(model.suggestions.isEmpty)
            let stored = try #require(try store.meeting(id: meeting)?.speakers.first)
            #expect(stored.name == "Bo")
            #expect(stored.nameSource == .person)
            #expect(said.lines.isEmpty)
        }
    }

    @Test func offersReadForAMeetingNoLongerOpenAreDropped() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let first = try Self.call([Self.unnamed(1, near: 0, at: 0.3)], in: store)
            let second = try Self.call(
                [MeetingSpeakerRecord(label: 1, name: "Bo", nameSource: .person)], in: store)
            model.open(first)
            let stale = try #require(model.suggesting)
            model.open(second)

            await stale.value

            #expect(model.openID == second)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func offersReadForAnOlderConversationAreDropped() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.3)
            let meeting = try Self.call([unsure], in: store)
            model.open(meeting)
            let stale = try #require(model.suggesting)
            model.rename(.speaker(unsure.id), to: "Bo", undo: nil)

            await stale.value

            #expect(model.conversation?.turns.first?.speaker == "Bo")
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func aNewerReadCancelsTheOnesItReplaces() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let unsure = Self.unnamed(1, near: 0, at: 0.3)
            let other = Self.unnamed(2, near: 1, at: 0.05)
            let meeting = try Self.call([unsure, other], in: store)
            let reads = Self.countReads(of: model)
            let undo = UndoManager()
            undo.groupsByEvent = false
            model.open(meeting)
            let opened = try #require(model.suggesting)
            undo.beginUndoGrouping()
            model.rename(.speaker(other.id), to: "Bo", undo: undo)
            undo.endUndoGrouping()
            let renamed = try #require(model.suggesting)
            undo.undo()
            let undone = try #require(model.suggesting)

            #expect(
                opened.isCancelled, "undo reads the meeting as opened again, so this answer is old")
            #expect(renamed.isCancelled)
            #expect(!undone.isCancelled)
            await opened.value
            await renamed.value
            await undone.value
            #expect(model.suggestions.mapValues(\.name) == [unsure.id: "Cy"])
            #expect(reads.withLock { $0 } == 1, "a read replaced before it ran never scans")
        }
    }

    @Test func voicesTooShortToJudgeReadNoVoiceprints() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let reads = Self.countReads(of: model)
            let meeting = try Self.call([Self.unnamed(1, near: 0, at: 0.1, speech: 29)], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggesting == nil)
            #expect(model.suggestions.isEmpty)
            #expect(reads.withLock { $0 } == 0)
        }
    }

    @Test func withNoVoiceprintsNothingIsOffered() async throws {
        try await withOffers { model, store, _ in
            let meeting = try Self.call([Self.unnamed(1, near: 0, at: 0.1)], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.isEmpty)
            #expect(model.error == nil)
        }
    }

    @Test(arguments: ["Cy", "Cy Lindqvist", "Lindqvist, Cy"])
    func aNameTheMeetingAlreadyHasIsNotOffered(name: String) async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let named = MeetingSpeakerRecord(
                label: 1, name: name, nameSource: .calendar, voice: Self.voice(near: 0, at: 0.6),
                speech: 40)
            let meeting = try Self.call([named, Self.unnamed(2, near: 0, at: 0.1)], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func aVoiceNearestAPersonTheMeetingHasIsNotSaidToSoundLikeTheNext() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy", "Dee"], in: store)
            let cy = MeetingSpeakerRecord(label: 1, name: "Cy", nameSource: .meet)
            let between = MeetingSpeakerRecord(label: 2, voice: [0.8, 0.6, 0], speech: 40)
            let meeting = try Self.call([cy, between], in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func aCallStillRecordingOffersNothing() async throws {
        try await withOffers { model, store, _ in
            try Self.learn(["Cy"], in: store)
            let meeting = try Self.call(
                [Self.unnamed(1, near: 0, at: 0.3)], state: .recording, in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggesting == nil)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func twentyVoicesWithLongAndAccentedNamesAreEachOffered() async throws {
        try await withOffers { model, store, said in
            let size = Self.people.count + 1
            try Self.learn(Self.people, size: size, in: store)
            let voices = Self.people.indices.map { person in
                MeetingSpeakerRecord(
                    label: person + 1, voice: Self.voice(near: person, at: 0.3, size: size),
                    speech: 40)
            }
            let meeting = try Self.call(voices, in: store)
            await Self.open(meeting, in: model)
            #expect(model.suggestions.count == 20)
            for (person, voice) in voices.enumerated() {
                #expect(model.suggestions[voice.id]?.name == Self.people[person])
            }

            model.accept(voices[2].id, undo: nil)
            await model.suggesting?.value

            let stored = try #require(try store.meeting(id: meeting)?.speakers)
            #expect(
                stored.first { $0.id == voices[2].id }?.name
                    == "Zo\u{EB} \u{C5}ngstr\u{F6}m-\u{D8}vergaard")
            #expect(model.suggestions.count == 19)
            #expect(said.lines == ["Speaker 3 named Zo\u{EB} \u{C5}ngstr\u{F6}m-\u{D8}vergaard"])
        }
    }
}
