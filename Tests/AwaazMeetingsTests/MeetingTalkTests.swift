import AwaazMeetings
import Foundation
import Testing

// ADR 0017 D57
@Suite struct MeetingTalkTests {
    struct Score: Equatable {
        var right = 0
        var wrong = 0
        var silent = 0
        var missed = 0
    }

    @Test(arguments: TalkCase.all)
    func theTalkNamesTheVoicesItPointsAtAndNoOther(talk: TalkCase) {
        #expect(talk.heard == talk.answers)
    }

    @Test func theTableHoldsNoWrongName() {
        var score = Score()
        for talk in TalkCase.all {
            let heard = talk.heard
            for voice in talk.voices where talk.given[voice] == nil {
                switch (heard[voice]?.names, talk.answers[voice]?.names) {
                case (nil, nil): score.silent += 1
                case (nil, _): score.missed += 1
                case (let names, let answer) where names == answer: score.right += 1
                default: score.wrong += 1
                }
            }
        }
        #expect(TalkCase.all.count == 189)
        #expect(score == Score(right: 71, wrong: 0, silent: 152, missed: 0))
    }

    @Test(arguments: TalkCase.all)
    func aClueIsWordsOfTheLineItNamesAndOfTheVoiceThatSaidIt(talk: TalkCase) throws {
        for suggestion in talk.suggestions.values.joined() {
            let line = try #require(talk.lines.first { $0.id == suggestion.clue.line })
            #expect(line.text.contains(suggestion.clue.words))
            #expect(line.voice == suggestion.clue.speaker)
        }
    }

    @Test func linesInAnyOrderReadTheSame() {
        let tom = InviteList(people: [InviteList.Person(name: "Tom Becker")])
        let voice = UUID()
        let lines = [
            MeetingTalk.Line(
                id: 1, voice: .speaker(voice), start: 0, end: 2, text: "Done on my side."),
            MeetingTalk.Line(id: 2, voice: .you, start: 2.4, end: 3, text: "Thanks, Tom."),
        ]
        #expect(MeetingTalk(lines.reversed(), invited: tom).suggestions[voice]?.count == 1)
    }

    @Test func aLineNoVoiceCoversEndsWhatTheTurnsAroundItSayOfEachOther() {
        let tom = InviteList(people: [InviteList.Person(name: "Tom Becker")])
        let voice = UUID()
        let lines = [
            MeetingTalk.Line(
                id: 1, voice: .speaker(voice), start: 0, end: 2, text: "Done on my side."),
            MeetingTalk.Line(id: 2, voice: nil, start: 2.2, end: 3, text: "Mine is done too."),
            MeetingTalk.Line(id: 3, voice: .you, start: 3.2, end: 4, text: "Thanks, Tom."),
        ]
        #expect(MeetingTalk(lines, invited: tom).suggestions.isEmpty)
    }

    @Test(arguments: [
        (
            "Tom, can you say how the move to the new billing pages went for the two teams last week?",
            "Tom, can you say how the move to the new billing pages..."
        ),
        (
            "So what do you think about moving the whole launch to the second week, Tom?",
            "...you think about moving the whole launch to the second week, Tom"
        ),
        (
            "What do you think about moving the launch to Monday, Tom?",
            "What do you think about moving the launch to Monday, Tom"
        ),
    ])
    func aLongQuestionIsCutAroundTheNameAndSaysSo(asked: String, quoted: String) throws {
        let tom = InviteList(people: [InviteList.Person(name: "Tom Becker")])
        let voice = UUID()
        let lines = [
            MeetingTalk.Line(id: 1, voice: .you, start: 0, end: 6, text: asked),
            MeetingTalk.Line(
                id: 2, voice: .speaker(voice), start: 6.2, end: 8, text: "It went well."),
        ]
        let offered = try #require(MeetingTalk(lines, invited: tom).suggestions[voice])
        #expect(offered.map(\.clue.words) == [quoted])
    }

    // ADR 0017 D59
    @Test func aNameWithNothingToReadInItIsNeverHeardAndATitleIsNoFirstName() {
        let invites = InviteList(
            people: ["", "(", ",", "Dr.", "Dr. Tom Becker (Kestrel)"].map {
                InviteList.Person(name: $0)
            })
        let voice = UUID()
        let lines = [
            MeetingTalk.Line(
                id: 1, voice: .speaker(voice), start: 0, end: 2, text: "Done on my side."),
            MeetingTalk.Line(id: 2, voice: .you, start: 2.4, end: 3, text: "Thanks, Tom."),
        ]
        let offered = MeetingTalk(lines, invited: invites, named: [UUID(): "("]).suggestions
        #expect(offered[voice]?.map(\.name) == ["Dr. Tom Becker (Kestrel)"])
    }

    // ADR 0017 D71
    @Test func whateverIsSaidNoOneButAFreeInviteeIsOffered() {
        var random = Seeded(state: 57)
        let invites = InviteList(
            you: "Ines Okafor",
            people: [
                InviteList.Person(name: "Tom Becker"), InviteList.Person(name: "Lena Ruiz"),
                InviteList.Person(name: "Priya Raman"), InviteList.Person(name: "Priya Nair"),
                InviteList.Person(name: "Will Archer"),
                InviteList.Person(name: "Raj Patel", declined: true),
            ])
        let free: Set = ["Lena Ruiz", "Priya Raman", "Priya Nair", "Will Archer"]
        let voices = (0..<4).map { _ in UUID() }
        let pieces = [
            "Tom", "Tom's", "tom", "Lena", "Lena Ruiz", "Priya", "Priya Nair", "Will", "Raj",
            "Ines", "Sam", "thanks", "thank you", "hi", "this is", "I'm", "my name is", "here",
            "over to", "can you", "what do you think", "is out", "and", "for", "she", "okay",
            "mm-hmm", ",", ",", ".", ".", "?", "?", "...", "--", "\n", "'", "\u{2019}", "(", "\"",
            "\u{1F600}", "e\u{301}", "3.5", "a.m.", "",
        ]
        var offers = 0
        for _ in 0..<1500 {
            var clock = 0.0
            let lines = (0..<Int.random(in: 0...9, using: &random)).map { index in
                let words = (0..<Int.random(in: 0...7, using: &random)).compactMap { _ in
                    pieces.randomElement(using: &random)
                }
                let start = clock + Double.random(in: 0...3, using: &random)
                clock = start + 1
                let speaker = Int.random(in: 0...5, using: &random)
                return MeetingTalk.Line(
                    id: Int64(index),
                    voice: speaker == 5
                        ? nil : speaker == 4 ? .you : .speaker(voices[speaker]),
                    start: start, end: clock, text: words.joined(separator: " "))
            }
            let offered = MeetingTalk(
                lines, invited: invites, named: [voices[0]: "Tom Becker"]
            ).suggestions
            offers += offered.count
            #expect(offered[voices[0]] == nil)
            for suggestions in offered.values {
                #expect((1...2).contains(suggestions.count))
                #expect(free.isSuperset(of: suggestions.map(\.name)))
                #expect(suggestions.allSatisfy { !$0.clue.words.isEmpty })
            }
        }
        #expect(offers > 0, "the made-up talk does reach the rules")
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
