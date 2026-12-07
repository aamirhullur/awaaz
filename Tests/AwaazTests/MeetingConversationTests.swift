import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D361
@MainActor @Suite struct MeetingConversationTests {
    struct Said {
        let track: MeetingLineRecord.Track
        var speaker: UUID?
        let start: TimeInterval
        let end: TimeInterval
        let text: String
    }

    static func conversation(
        _ said: [Said], speakers: [MeetingSpeakerRecord] = []
    ) -> MeetingConversation {
        let meeting = MeetingRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: 0),
            endedAt: Date(timeIntervalSinceReferenceDate: (said.map(\.end).max() ?? 0) + 1),
            appName: "Parley", state: .ready, locale: "en_US")
        let lines = said.enumerated().map { index, said in
            MeetingLineRecord(
                id: Int64(index + 1), track: said.track, speakerID: said.speaker,
                start: said.start, end: said.end, heard: said.text.lowercased(), text: said.text)
        }
        return MeetingConversation(
            MeetingTranscript(meeting: meeting, speakers: speakers, lines: lines))
    }

    static func stretch(
        _ track: MeetingLineRecord.Track, speaker: UUID? = nil, from start: TimeInterval,
        lines count: Int, each length: TimeInterval, apart pause: TimeInterval
    ) -> [Said] {
        (0..<count).map { index in
            let begins = start + Double(index) * (length + pause)
            return Said(
                track: track, speaker: speaker, start: begins, end: begins + length,
                text: "Line \(index + 1) of a long stretch.")
        }
    }

    @Test func aTurnUnderFortySecondsStaysOneParagraphThroughItsPauses() {
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 5, text: "The build is green again."),
            Said(track: .call, start: 6.4, end: 10, text: "I fixed the flaky test."),
            Said(track: .call, start: 13, end: 17, text: "Next, the release notes."),
            Said(track: .call, start: 25, end: 30, text: "Those can wait until Monday."),
        ])
        #expect(conversation.turns.map(\.speaker) == ["Them"])
        #expect(conversation.turns.map(\.start) == [0])
        #expect(
            conversation.turns.map(\.text) == [
                "The build is green again. I fixed the flaky test. Next, the release notes. Those can wait until Monday."
            ])
    }

    @Test func aLongTurnBreaksAtTheFirstSentenceEndPastFortySeconds() {
        var said = Self.stretch(.call, from: 0, lines: 7, each: 5, apart: 0.5)
        said += [
            Said(track: .call, start: 38.5, end: 43, text: "And the street is closed on Saturday"),
            Said(
                track: .call, start: 43.5, end: 47, text: "for the market, so park by the library,"),
            Said(track: .call, start: 47.5, end: 50, text: "it is a short walk from there."),
            Said(track: .call, start: 50.5, end: 54, text: "Bring a coat, too."),
        ]
        let conversation = Self.conversation(said)
        #expect(conversation.turns.map { MeetingConversation.clock($0.start) } == ["0:00", "0:50"])
        #expect(conversation.turns.map(\.lines.count) == [10, 1])
        #expect(conversation.turns.map(\.text).last == "Bring a coat, too.")
        for turn in conversation.turns {
            #expect(MeetingConversation.endsASentence(turn.text), "\(turn.text)")
        }
        let paragraphs = conversation.markdown().components(separatedBy: "\n\n").dropFirst(2)
        #expect(
            paragraphs.last == "**Them** (0:50): Bring a coat, too.\n",
            "Copy as Markdown breaks where the page does")
    }

    @Test func aLongTurnWithNoSentenceEndRunsOnRatherThanBreakMidSentence() {
        let said = (0..<12).map { index in
            Said(
                track: .call, start: Double(index) * 5, end: Double(index) * 5 + 4.5,
                text: "and then part \(index + 1) of one long thought")
        }
        let conversation = Self.conversation(said)
        #expect(conversation.turns.count == 1)
        #expect(conversation.turns.first?.lines.count == 12)
    }

    @Test func aSentenceEndsAtItsStopEvenInsideQuotes() {
        #expect(MeetingConversation.endsASentence("She said \"yes.\""))
        #expect(MeetingConversation.endsASentence("Really? "))
        #expect(MeetingConversation.endsASentence("(See the notes.)"))
        #expect(!MeetingConversation.endsASentence("so park by the library,"))
        #expect(!MeetingConversation.endsASentence("and then"))
        #expect(!MeetingConversation.endsASentence(""))
    }

    @Test func aLongStretchOfOneVoiceBreaksOnceAParagraphRunsFortySeconds() {
        let conversation = Self.conversation(
            Self.stretch(.call, from: 0, lines: 30, each: 5, apart: 0.5))
        #expect(conversation.turns.map(\.speaker) == ["Them", "Them", "Them", "Them"])
        #expect(
            conversation.turns.map { MeetingConversation.clock($0.start) } == [
                "0:00", "0:44", "1:28", "2:12",
            ])
        #expect(conversation.turns.map(\.lines.count) == [8, 8, 8, 6])
        for turn in conversation.turns.dropLast() {
            let lastEnd = turn.lines.last?.end ?? 0
            let beforeLast = turn.lines.dropLast().last?.end ?? 0
            #expect(lastEnd - turn.start >= MeetingConversation.paragraphLength)
            #expect(beforeLast - turn.start < MeetingConversation.paragraphLength)
        }
    }

    @Test func aLineLongerThanTheLimitStaysWhole() {
        let long = "One line that runs for most of a minute without a pause."
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 55, text: long),
            Said(track: .call, start: 55.5, end: 58, text: "And then a short one."),
        ])
        #expect(conversation.turns.map(\.text) == [long, "And then a short one."])
        #expect(conversation.turns.map(\.start) == [0, 55.5])
    }

    @Test func aShortBackAndForthKeepsOneTurnPerChangeOfVoice() {
        let conversation = Self.conversation([
            Said(track: .you, start: 0, end: 3, text: "Are we still on for Friday?"),
            Said(track: .you, start: 3.8, end: 6, text: "I can move it."),
            Said(track: .call, start: 6.5, end: 9, text: "Friday works."),
            Said(track: .you, start: 9.5, end: 12, text: "Great, ten o'clock then."),
            Said(track: .call, start: 12.3, end: 15, text: "See you then."),
        ])
        #expect(conversation.turns.map(\.speaker) == ["You", "Them", "You", "Them"])
        #expect(conversation.turns.map(\.start) == [0, 6.5, 9.5, 12.3])
        #expect(
            conversation.turns.first?.text == "Are we still on for Friday? I can move it.")
    }

    @Test func sortedSpeakersAndYouBreakByTheSameRule() {
        let sam = MeetingSpeakerRecord(label: 2, name: "Sam", nameSource: .person)
        let conversation = Self.conversation(
            [
                Said(track: .you, start: 0, end: 4, text: "First point."),
                Said(track: .you, start: 6, end: 9, text: "Second point."),
            ]
                + Self.stretch(.call, speaker: sam.id, from: 10, lines: 10, each: 5, apart: 0.5)
                + [
                    Said(track: .call, speaker: sam.id, start: 70, end: 72, text: "After a pause.")
                ],
            speakers: [sam])
        #expect(conversation.turns.map(\.speaker) == ["You", "Sam", "Sam"])
        #expect(conversation.turns.map(\.start) == [0, 10, 54])
        #expect(conversation.lineCounts == [.you: 2, .speaker(sam.id): 11])
    }

    @Test func everyLineKeepsItsPlaceAndItsWords() {
        var said: [Said] = []
        var time: TimeInterval = 0
        let pauses: [TimeInterval] = [0.2, 0.7, 1.4, 1.5, 2.5, 0.0, 9.0]
        for index in 0..<200 {
            let track: MeetingLineRecord.Track = index % 7 < 5 ? .call : .you
            let length = Double(index % 9 + 1)
            said.append(
                Said(
                    track: track, start: time, end: time + length,
                    text: "Line \(index + 1) says \(index % 5 + 1) things."))
            time += length + pauses[index % pauses.count]
        }
        let conversation = Self.conversation(said)
        #expect(conversation.turns.flatMap(\.lines) == conversation.transcript.lines)
        #expect(
            conversation.turns.map(\.text).joined(separator: " ")
                == said.map(\.text).joined(separator: " "))
        #expect(conversation.turns.allSatisfy { $0.start == $0.lines.first?.start })
        #expect(Set(conversation.turns.map(\.id)).count == conversation.turns.count)
    }

    // ADR 0011 D363
    @Test func copyAsMarkdownGivesEachParagraphItsOwnTime() {
        let said = Self.stretch(.call, from: 0, lines: 30, each: 5, apart: 0.5)
        let conversation = Self.conversation(said)
        let paragraphs = conversation.markdown().components(separatedBy: "\n\n").dropFirst(2)
        func text(_ lines: Range<Int>) -> String {
            said[lines].map(\.text).joined(separator: " ")
        }
        #expect(
            Array(paragraphs) == [
                "**Them** (0:00): \(text(0..<8))",
                "**Them** (0:44): \(text(8..<16))",
                "**Them** (1:28): \(text(16..<24))",
                "**Them** (2:12): \(text(24..<30))\n",
            ])
    }
}
