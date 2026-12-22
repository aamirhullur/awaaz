import AwaazStore
import Foundation
import Testing
import os

@testable import Awaaz

// ADR 0011 D421
// ADR 0011 D422
@MainActor @Suite struct SaidNameTests {
    struct Call {
        let meeting: UUID
        let asked: UUID
        let priya: UUID
        let thanks: Int64
        let why: String
    }

    struct Unreadable: Error {}

    static let name = "Tom Becker"

    static func call(
        _ kind: SpeakerClue.Kind = .thanked, words: String = "Thanks, Tom",
        voice: [Float]? = nil, speech: Double = 40,
        beside priya: MeetingSpeakerRecord = MeetingSpeakerRecord(
            label: 1, name: "Priya", nameSource: .meet),
        state: MeetingRecord.State = .ready, in store: TakeStore
    ) throws -> Call {
        let meeting = MeetingRecord(
            startedAt: MeetingsModelTests.now.addingTimeInterval(-600),
            endedAt: MeetingsModelTests.now.addingTimeInterval(-60), appName: "Zoom",
            state: .sorting, locale: "en_US")
        try store.createMeeting(meeting)
        let said = [
            "The report is done.", "Thanks, Tom. What about the totals?", "They match.",
        ]
        let lines = try said.enumerated().map { index, text in
            try store.appendLine(
                to: meeting.id, track: .call, start: Double(index * 5),
                end: Double(index * 5 + 4), heard: text.lowercased(), text: text)
        }
        let asked = MeetingSpeakerRecord(
            label: 2, voice: voice, speech: voice == nil ? nil : speech,
            clue: SpeakerClue(name: name, kind: kind, line: lines[1], words: words))
        try store.completeSpeakerSorting(
            of: meeting.id, speakers: [priya, asked],
            lines: [lines[0]: asked.id, lines[1]: priya.id, lines[2]: asked.id])
        if state == .recording {
            try store.endMeeting(
                id: meeting.id, at: MeetingsModelTests.now, state: .recording)
        }
        return Call(
            meeting: meeting.id, asked: asked.id, priya: priya.id, thanks: lines[1],
            why: "Priya said \"Thanks, Tom\" right after this voice.")
    }

    func withCall(
        _ body: (MeetingsModel, TakeStore, SpeakerSuggestionTests.Said) async throws -> Void
    ) async throws {
        try await SpeakerSuggestionTests().withOffers(body)
    }

    static func grouped(_ change: (UndoManager) -> Void) -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        change(undo)
        undo.endUndoGrouping()
        return undo
    }

    @Test(arguments: [
        (SpeakerClue.Kind.introduced, "This voice said \"Thanks, Tom\"."),
        (SpeakerClue.Kind.asked, "You said \"Thanks, Tom\" and this voice answered."),
        (SpeakerClue.Kind.greeted, "You said \"Thanks, Tom\" right before this voice."),
        (SpeakerClue.Kind.thanked, "You said \"Thanks, Tom\" right after this voice."),
        (
            SpeakerClue.Kind.last,
            "Everyone else invited is matched to a voice, so this may be Tom Becker."
        ),
    ])
    func eachClueHasItsOwnSentence(kind: SpeakerClue.Kind, why: String) {
        let clue = SpeakerClue(name: Self.name, kind: kind, line: 4, words: "Thanks, Tom")
        let suggested = SuggestedName(name: Self.name, reason: .said(clue, by: "You"))
        #expect(suggested.why == why)
        #expect(
            suggested.line == (kind == .last ? nil : 4),
            "with no words of its own the last one left has no line to show")
    }

    @Test func aVoiceTheTalkPointsAtIsAskedAboutWithTheRealWords() async throws {
        try await withCall { model, store, _ in
            let reads = SpeakerSuggestionTests.countReads(of: model)
            let call = try Self.call(in: store)
            model.open(call.meeting)
            let asked = try #require(model.suggestions[call.asked])
            #expect(asked.name == Self.name)
            #expect(asked.why == call.why)
            #expect(asked.line == call.thanks)
            #expect(model.suggestions.count == 1)
            #expect(model.suggesting == nil)
            #expect(reads.withLock { $0 } == 0, "with no voice to judge no voiceprint is read")
            #expect(
                model.conversation?.turns.map(\.speaker) == ["Speaker 2", "Priya", "Speaker 2"],
                "nobody is named until the person says so")
        }
    }

    @Test func oneClickNamesTheVoiceAndUndoTakesBackTheNameAndWhatItTaught() async throws {
        try await withCall { model, store, said in
            let call = try Self.call(voice: [1, 0, 0], in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            #expect(model.suggestions[call.asked]?.why == call.why)

            let undo = Self.grouped { model.accept(call.asked, undo: $0) }
            await model.suggesting?.value

            #expect(model.conversation?.turns.map(\.speaker) == [Self.name, "Priya", Self.name])
            #expect(model.suggestions.isEmpty)
            #expect(said.lines == ["Speaker 2 named Tom Becker"])
            #expect(try store.voiceprints().map(\.name) == [Self.name])
            let named = try store.meeting(id: call.meeting)?.speakers.first { $0.id == call.asked }
            #expect(named?.nameSource == .person)
            #expect(named?.clue == nil, "an answered question is not kept")

            undo.undo()
            await model.suggesting?.value

            #expect(
                model.conversation?.turns.map(\.speaker) == ["Speaker 2", "Priya", "Speaker 2"])
            #expect(try store.voiceprints().isEmpty)
            #expect(model.suggestions[call.asked]?.why == call.why)
        }
    }

    @Test func theQuestionIsThereInTheNextLaunchUntilItIsAnswered() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(in: store)
            model.open(call.meeting)
            for launch in 0..<2 {
                let next = MeetingsModel(center: NotificationCenter())
                next.store = store
                next.open(call.meeting)
                #expect(next.suggestions.mapValues(\.name) == [call.asked: Self.name], "\(launch)")
            }
            model.rename(.speaker(call.asked), to: "Raj", undo: nil)
            #expect(model.suggestions.isEmpty)
            let after = MeetingsModel(center: NotificationCenter())
            after.store = store
            after.open(call.meeting)
            #expect(after.suggestions.isEmpty, "a name typed over the question answers it")
        }
    }

    @Test func nothingIsAskedWhenTheVoiceSoundsLikeSomeoneElse() async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Cy"], in: store)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 0, at: 0.3), in: store)
            model.open(call.meeting)
            #expect(model.suggestions.isEmpty, "not even until the voiceprints are read")
            await model.suggesting?.value
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func nothingIsAskedWhenTheVoiceIsNotTheOneKnownByThatName() async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Tom"], in: store)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 1, at: 0.05), in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test(arguments: ["Tom", "Becker, Tom", "Dr. Tom A. Becker"])
    func aVoiceAndATalkThatAgreeAskOneQuestionUnderTheKnownName(known: String) async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn([known], in: store)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 0, at: 0.3), in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            let asked = try #require(model.suggestions[call.asked])
            #expect(asked.name == known, "the name already taught, not a second voiceprint")
            #expect(asked.why == call.why)
        }
    }

    @Test(arguments: [MeetingSpeakerRecord.NameSource.meet, .calendar])
    func aVoiceNearSomeoneTheMeetingHasIsStillAskedAbout(
        source: MeetingSpeakerRecord.NameSource
    ) async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Nadia"], in: store)
            let nadia = MeetingSpeakerRecord(
                label: 1, name: "Nadia", nameSource: source, voice: [1, 0, 0], speech: 40)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 0, at: 0.35), beside: nadia, in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [call.asked: Self.name])
        }
    }

    @Test func namingOneVoiceLeavesTheQuestionAboutAnother() async throws {
        try await withCall { model, store, _ in
            let other = MeetingSpeakerRecord(label: 1, voice: [1, 0, 0], speech: 40)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 0, at: 0.35), beside: other, in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [call.asked: Self.name])
            model.rename(.speaker(other.id), to: "Nadia", undo: nil)
            await model.suggesting?.value
            #expect(try store.voiceprints().map(\.name) == ["Nadia"])
            #expect(model.suggestions.mapValues(\.name) == [call.asked: Self.name])
        }
    }

    @Test func aPersonTheTalkPointsAtOneVoiceForIsNotOfferedToAnother() async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Tom"], in: store)
            let near = SpeakerSuggestionTests.unnamed(1, near: 0, at: 0.3)
            let call = try Self.call(voice: [0, 1, 0], speech: 10, beside: near, in: store)
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [call.asked: Self.name])
            model.rename(.speaker(call.asked), to: "Raj", undo: nil)
            await model.suggesting?.value
            #expect(model.suggestions.mapValues(\.name) == [near.id: "Tom"])
        }
    }

    @Test func theQuestionsOfAMeetingShowTogether() async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Cy"], in: store)
            let near = SpeakerSuggestionTests.unnamed(1, near: 0, at: 0.3)
            let call = try Self.call(beside: near, in: store)
            model.open(call.meeting)
            #expect(model.suggestions.isEmpty, "one alone would move as the other came")
            await model.suggesting?.value
            let both = [call.asked: Self.name, near.id: "Cy"]
            #expect(model.suggestions.mapValues(\.name) == both)
        }
    }

    @Test func theLastOneLeftIsAskedAboutUntilTheNamesItRestsOnAreCorrected() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(.last, voice: [1, 0, 0], in: store)
            try store.appendLine(
                to: call.meeting, track: .you, start: 20, end: 22, heard: "good", text: "Good.")
            await SpeakerSuggestionTests.open(call.meeting, in: model)
            model.rename(.you, to: "Ines", undo: nil)
            await model.suggesting?.value
            #expect(
                model.suggestions[call.asked]?.why
                    == "Everyone else invited is matched to a voice, so this may be Tom Becker.")

            let undo = Self.grouped { model.rename(.speaker(call.priya), to: "Raj", undo: $0) }
            #expect(model.suggestions.isEmpty, "Priya was invited and has no voice now")
            await model.suggesting?.value
            #expect(model.suggestions.isEmpty)

            undo.undo()
            await model.suggesting?.value
            #expect(model.suggestions.mapValues(\.name) == [call.asked: Self.name])
        }
    }

    @Test func aCutQuoteIsAskedWithItsDotsAndCheckedWithoutThem() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(words: "...Tom. What about the...", in: store)
            model.open(call.meeting)
            #expect(
                model.suggestions[call.asked]?.why
                    == "Priya said \"...Tom. What about the...\" right after this voice.")
            try store.updateLine(id: call.thanks, text: "Thanks, Tim. What about the totals?")
            model.reload()
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func aVoiceLikeNobodyKnownIsAskedAboutOnceTheVoiceprintsAreRead() async throws {
        try await withCall { model, store, _ in
            try SpeakerSuggestionTests.learn(["Cy"], in: store)
            let call = try Self.call(
                voice: SpeakerSuggestionTests.voice(near: 1, at: 0.05), in: store)
            model.open(call.meeting)
            #expect(model.suggestions.isEmpty)
            await model.suggesting?.value
            #expect(model.suggestions.mapValues(\.why) == [call.asked: call.why])
        }
    }

    @Test func withVoiceprintsUnreadableAJudgedVoiceIsNotAskedAbout() async throws {
        try await withCall { model, store, _ in
            model.readVoiceprints = { _ in throw Unreadable() }
            let judged = try Self.call(voice: [1, 0, 0], in: store)
            await SpeakerSuggestionTests.open(judged.meeting, in: model)
            #expect(model.suggestions.isEmpty, "who it sounds like is not known")
            let short = try Self.call(voice: [1, 0, 0], speech: 10, in: store)
            await SpeakerSuggestionTests.open(short.meeting, in: model)
            #expect(model.suggestions.mapValues(\.name) == [short.asked: Self.name])
        }
    }

    @Test func aPersonTheMeetingAlreadyHasIsNotAskedAboutAgain() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(in: store)
            model.open(call.meeting)
            for known in ["tom", "Becker, Tom", "Tom A. Becker"] {
                model.rename(.speaker(call.priya), to: known, undo: nil)
                #expect(model.suggestions.isEmpty, "\(known) is Tom Becker")
            }
            model.rename(.speaker(call.priya), to: "Tom Okafor", undo: nil)
            #expect(
                model.suggestions[call.asked]?.why
                    == "Tom Okafor said \"Thanks, Tom\" right after this voice.",
                "the reason names its speaker as the page does")
        }
    }

    @Test func aLineThatNoLongerSaysTheWordsAsksNothing() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(in: store)
            try store.updateLine(id: call.thanks, text: "Thanks, Tim. What about the totals?")
            model.open(call.meeting)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func aCallStillRecordingAsksNothing() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(state: .recording, in: store)
            model.open(call.meeting)
            #expect(model.conversation?.transcript.speakers.contains { $0.clue != nil } == true)
            #expect(model.suggestions.isEmpty)
        }
    }

    @Test func choosingTheReasonClosesThePopoverAndGoesToTheLine() async throws {
        try await withCall { model, store, _ in
            let call = try Self.call(in: store)
            model.open(call.meeting)
            let suggestion = try #require(
                SpeakerSuggestion(
                    for: .speaker(call.asked), in: model.suggestions, canRename: true,
                    accept: { model.accept($0, undo: nil) }, show: { model.reveal($0) }))
            var isOpen = true
            let shown = suggestion.closing { isOpen = false }

            let show = try #require(shown.show)
            show()

            #expect(!isOpen)
            #expect(model.revealed == call.thanks)
            #expect(model.scrollRequest == model.conversation?.turn(holding: call.thanks)?.id)
            #expect(model.suggestions[call.asked]?.name == Self.name, "looking answers nothing")

            shown.accept()
            #expect(model.conversation?.name(of: .speaker(call.asked)) == Self.name)
        }
    }
}
