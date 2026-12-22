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
        _ said: [Said], speakers: [MeetingSpeakerRecord] = [], keeping starts: Set<String> = []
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
            MeetingTranscript(meeting: meeting, speakers: speakers, lines: lines),
            keeping: Set(lines.filter { starts.contains($0.text) }.map(\.id)))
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

    // ADR 0017 D68
    @Test func aVoiceIsUnnamedUntilItHasANameAndThePersonsOwnNeverIs() {
        let you = MeetingSpeakerRecord(label: 1, nameSource: .you)
        let priya = MeetingSpeakerRecord(label: 2, name: "Priya", nameSource: .meet)
        let third = MeetingSpeakerRecord(label: 3)
        let yours = Said(track: .you, speaker: you.id, start: 0, end: 2, text: "Hi.")
        let hers = Said(track: .call, speaker: priya.id, start: 3, end: 5, text: "Hello.")
        let theirs = Said(track: .call, speaker: third.id, start: 6, end: 8, text: "Hey.")
        let unsorted = Said(track: .call, start: 9, end: 11, text: "Morning.")
        #expect(!Self.conversation([yours, hers], speakers: [you, priya]).hasUnnamedVoice)
        #expect(
            Self.conversation([yours, hers, theirs], speakers: [you, priya, third])
                .hasUnnamedVoice)
        #expect(Self.conversation([yours, unsorted], speakers: [you]).hasUnnamedVoice)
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

    @Test func aLateLineAnywhereKeepsEveryParagraphStartAlreadyShown() {
        var them = Self.stretch(.call, from: 0, lines: 7, each: 5, apart: 0.5)
        them += [
            Said(track: .call, start: 39, end: 40.5, text: "That is all for the build."),
            Said(track: .call, start: 41, end: 45, text: "Now the release notes."),
            Said(track: .call, start: 45.5, end: 50, text: "They go out on Monday."),
        ]
        func starts(_ conversation: MeetingConversation) -> Set<String> {
            Set(conversation.turns.compactMap { $0.lines.first?.text })
        }
        let shown = Self.conversation(them)
        #expect(shown.turns.map { MeetingConversation.clock($0.start) } == ["0:00", "0:41"])
        for late in stride(from: 0.25, through: 49.75, by: 0.5) {
            let said = (them + [Said(track: .you, start: late, end: late + 0.2, text: "Right.")])
                .sorted { $0.start < $1.start }
            let byTime = Self.conversation(said)
            let after = Self.conversation(said, keeping: starts(shown))
            #expect(
                starts(shown).isSubset(of: starts(after)),
                "a You line at \(late) s keeps every paragraph start already shown")
            #expect(after.turns.flatMap(\.lines) == after.transcript.lines)
            #expect(byTime.turns.flatMap(\.lines) == byTime.transcript.lines)
        }
    }

    @Test func aParagraphBreaksOnALineEndingExactlyAtFortySeconds() {
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 20, text: "First half of the plan."),
            Said(track: .call, start: 20.5, end: 40, text: "Second half of the plan."),
            Said(track: .call, start: 40.5, end: 44, text: "Questions?"),
        ])
        #expect(conversation.turns.map(\.start) == [0, 40.5])
    }

    @Test func aParagraphBreaksAfterTheFirstLineToCrossFortySecondsWhenItEndsASentence() {
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 30, text: "Most of the plan."),
            Said(track: .call, start: 30.5, end: 41, text: "The rest of it."),
            Said(track: .call, start: 41.5, end: 44, text: "Questions?"),
        ])
        #expect(conversation.turns.map(\.start) == [0, 41.5])
    }

    @Test func aLineOfOnlyAStopEndsTheSentenceBeforeIt() {
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 38, text: "So that leaves the budget"),
            Said(track: .call, start: 38.5, end: 41, text: "..."),
            Said(track: .call, start: 41.5, end: 44, text: "Anyway."),
        ])
        #expect(conversation.turns.map(\.start) == [0, 41.5])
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

    @Test(arguments: [
        "She said \"yes.\"", "Really? ", "(See the notes.)", "Wait!", "So...", "So\u{2026}",
        "Done.}", "\u{00AB}Oui.\u{00BB}", "\u{00BB}Ja.\u{00AB}", "\u{2039}Non.\u{203A}",
        "Theek hai\u{0964}", "Bas\u{0965}", "Hao\u{3002}", "Shi ma\u{FF1F}", "Hao\u{FF01}", "?",
        "We meet at 10.30 on Friday, as agreed.", "It costs 3.5 now.",
    ])
    func aSentenceEnds(_ text: String) {
        #expect(MeetingConversation.endsASentence(text))
    }

    @Test(arguments: [
        "so park by the library,", "and then", "", "\")", "we meet at 10.30", "it grew 3.5",
        "I asked Dr.", "talk to Mr.", "and Mrs.", "for example, e.g.", "that is, i.e.",
        "Main St.", "the home team vs.",
    ])
    func aSentenceGoesOn(_ text: String) {
        #expect(!MeetingConversation.endsASentence(text))
    }

    @Test func numbersAndAbbreviationsKeepAParagraphOpenPastFortySeconds() {
        let conversation = Self.conversation([
            Said(track: .call, start: 0, end: 38, text: "The meeting moved to 10.30"),
            Said(track: .call, start: 38.5, end: 42, text: "and the budget grew 3.5"),
            Said(track: .call, start: 42.5, end: 45, text: "according to Dr."),
            Said(track: .call, start: 45.5, end: 48, text: "Okafor, who signed it."),
            Said(track: .call, start: 48.5, end: 50, text: "Next item."),
        ])
        #expect(conversation.turns.map(\.start) == [0, 48.5])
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
