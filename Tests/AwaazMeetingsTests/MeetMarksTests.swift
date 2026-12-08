import Foundation
import Testing

@testable import AwaazMeetings

// ADR 0017 D42
@Suite struct MeetMarksTests {
    typealias Mark = MeetMarks.Mark
    typealias Line = MeetMarks.Line

    /// Lines said in turn by Tamsin, Odile, Tamsin and Bram, with Meet's marks for them `late` seconds late.
    static func call(late: Double) -> (lines: [Line], marks: MeetMarks, said: [String]) {
        let said = [
            ("Tamsin", 0.5, 4.0), ("Odile", 4.4, 6.0), ("Tamsin", 6.5, 12.0), ("Bram", 12.3, 13.1),
            ("Odile", 13.6, 20.0), ("Bram", 20.4, 22.0),
        ]
        let lines = said.map { Line(start: $0.1, end: $0.2) }
        let marks = MeetMarks(said.map { Mark(name: $0.0, start: $0.1 + late, end: $0.2 + late) })
        return (lines, marks, said.map(\.0))
    }

    @Test func aLineTakesTheNameMarkedOverMostOfIt() {
        let (lines, marks, said) = Self.call(late: 0)
        #expect(lines.map { marks.name(from: $0.start, to: $0.end, lag: 0) } == said)
    }

    @Test(arguments: [0.5, 1.0, 1.5])
    func marksThatRunLateAreLinedUpBeforeTheyNameALine(late: Double) {
        let (lines, marks, said) = Self.call(late: late)
        let unshifted = lines.map { marks.name(from: $0.start, to: $0.end, lag: 0) }
        #expect(unshifted != said, "late marks name some short line after the one before")
        let lag = marks.lag(over: lines)
        #expect(abs(lag - late) <= 0.25)
        #expect(lines.map { marks.name(from: $0.start, to: $0.end, lag: lag) } == said)
    }

    @Test func twoNamesWithNoClearWinnerNameNoOne() {
        let marks = MeetMarks([
            Mark(name: "Tamsin", start: 0, end: 2.1), Mark(name: "Odile", start: 1.9, end: 4),
        ])
        #expect(marks.name(from: 0, to: 4, lag: 0) == nil)
        #expect(marks.name(from: 0, to: 2.5, lag: 0) == "Tamsin")
    }

    @Test func aLineMarkedOverTooLittleOfItNamesNoOne() {
        let marks = MeetMarks([Mark(name: "Tamsin", start: 0, end: 1)])
        #expect(marks.name(from: 0, to: 4, lag: 0) == nil, "a quarter of the line")
        #expect(marks.name(from: 0, to: 3, lag: 0) == "Tamsin", "a third of it")
        #expect(MeetMarks([]).name(from: 0, to: 3, lag: 0) == nil)
    }

    // ADR 0017 D43
    @Test func aVoiceTakesTheNameMarkedOverMostOfItsLines() {
        let marks = MeetMarks([
            Mark(name: "Tamsin", start: 0, end: 4), Mark(name: "Odile", start: 4, end: 5),
            Mark(name: "Tamsin", start: 5, end: 10), Mark(name: "Bram", start: 10, end: 12),
        ])
        let naming = marks.names(of: [
            Line(start: 0, end: 5.2, voice: 0), Line(start: 5.2, end: 10, voice: 0),
            Line(start: 10, end: 12, voice: 1), Line(start: 12, end: 14, voice: 2),
        ])
        #expect(naming.voices == [0: "Tamsin", 1: "Bram"], "no mark covers the third voice")
        #expect(naming.lines.isEmpty)
    }

    @Test func aVoiceSplitBetweenNamesTakesNone() {
        let marks = MeetMarks([
            Mark(name: "Tamsin", start: 0, end: 4), Mark(name: "Odile", start: 4, end: 7),
            Mark(name: "Bram", start: 7, end: 10),
        ])
        let naming = marks.names(of: [
            Line(start: 0, end: 4, voice: 0), Line(start: 4, end: 7, voice: 0),
            Line(start: 7, end: 10, voice: 0),
        ])
        #expect(naming.voices.isEmpty)
    }

    @Test func aVoiceMarkedOverTooLittleOfItsLinesTakesNoName() {
        let marks = MeetMarks([Mark(name: "Tamsin", start: 0, end: 2)])
        let lines = [
            Line(start: 0, end: 2, voice: 0), Line(start: 3, end: 6, voice: 0),
            Line(start: 7, end: 10, voice: 0),
        ]
        #expect(marks.names(of: lines).voices.isEmpty, "2 s of 8 s is under a third")
        #expect(marks.names(of: Array(lines.prefix(2))).voices == [0: "Tamsin"], "2 s of 5 s")
    }

    @Test func aLineNoVoiceCoversTakesItsOwnName() {
        let marks = MeetMarks([
            Mark(name: "Tamsin", start: 0, end: 4), Mark(name: "Odile", start: 4, end: 7),
        ])
        let naming = marks.names(of: [
            Line(start: 0, end: 4, voice: 0), Line(start: 4.2, end: 7), Line(start: 8, end: 9),
        ])
        #expect(naming.voices == [0: "Tamsin"])
        #expect(naming.lines == ["Odile", nil])
    }

    /// Two minutes of Tamsin, Odile and Bram speaking 7 s each in turn, each voice its own, with Meet's marks for each turn a little late and a second long at the end.
    static func turns() -> (lines: [Line], marks: [Mark]) {
        let names = ["Tamsin", "Odile", "Bram"]
        let turns = (0..<15).map { (name: $0 % 3, start: Double($0) * 8) }
        return (
            turns.map { Line(start: $0.start, end: $0.start + 7, voice: $0.name) },
            turns.map { Mark(name: names[$0.name], start: $0.start + 0.3, end: $0.start + 8) }
        )
    }

    // ADR 0017 D42
    @Test func aNameMarkedThroughEveryoneElsesTurnsNamesNoOne() {
        let (lines, marks) = Self.turns()
        let stuck = MeetMarks(marks + [Mark(name: "Juno", start: 0, end: 120)])
        #expect(stuck.names(of: lines).voices == [0: "Tamsin", 1: "Odile", 2: "Bram"])
        #expect(stuck.name(from: 8, to: 15, lag: 0) == "Odile")
        #expect(stuck.lag(over: lines) == MeetMarks(marks).lag(over: lines))
    }

    @Test func someoneWhoTalksMostStillNamesTheirVoice() {
        var lines: [Line] = []
        var marks: [Mark] = []
        for turn in 0..<6 {
            let start = Double(turn) * 30
            lines.append(Line(start: start, end: start + 20, voice: 0))
            marks.append(Mark(name: "Bram", start: start + 0.3, end: start + 22))
            lines.append(Line(start: start + 20.5, end: start + 21.5, voice: 1))
            marks.append(Mark(name: "Tamsin", start: start + 20.8, end: start + 22.5))
            lines.append(Line(start: start + 23, end: start + 29, voice: 1))
            marks.append(Mark(name: "Tamsin", start: start + 23.3, end: start + 30))
        }
        #expect(
            MeetMarks(marks).names(of: lines).voices == [0: "Bram", 1: "Tamsin"],
            "Bram's mark runs over Tamsin's short answers, not over most of her time")
    }

    @Test func aMarkOverTheWholeCallKeepsNamingAsQuickAsWithout() {
        var lines: [Line] = []
        var marks: [Mark] = []
        for turn in 0..<3000 {
            let start = Double(turn) * 2
            lines.append(Line(start: start, end: start + 1.5, voice: turn % 2))
            marks.append(Mark(name: turn % 2 == 0 ? "Tamsin" : "Odile", start: start, end: start + 1.5))
        }
        let plain = MeetMarks(marks)
        let stuck = MeetMarks([Mark(name: "Juno", start: 0, end: 6000)] + marks)
        func fastest(_ marks: MeetMarks) -> Duration {
            (0..<3).map { _ in ContinuousClock().measure { _ = marks.names(of: lines) } }.min()!
        }
        #expect(stuck.names(of: lines).voices == [0: "Tamsin", 1: "Odile"])
        #expect(fastest(stuck) < fastest(plain) * 20, "every line used to walk every mark since the long one")
    }

    @Test func aRecordsMarksAreSecondsFromTheMeetingsStartAndAnOpenTurnEndsNow() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var signals = MeetSignals()
        signals.list(["Tamsin", "Odile"], code: "abc-defg-hij")
        signals.speaking("Tamsin", at: start.addingTimeInterval(2))
        signals.stopped("Tamsin", at: start.addingTimeInterval(5))
        signals.speaking("Odile", at: start.addingTimeInterval(6))
        let marks = MeetMarks(signals, since: start, now: start.addingTimeInterval(9))
        #expect(
            marks.marks == [
                Mark(name: "Tamsin", start: 2, end: 5), Mark(name: "Odile", start: 6, end: 9),
            ])
        #expect(signals.everyone == ["Odile", "Tamsin"])
    }
}
