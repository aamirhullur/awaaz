import Testing

@testable import AwaazWriting

// ADR 0020 D9
@Suite struct SaidLinesTests {
    @Test(
        "gives the wanted lines of a case, and no others",
        arguments: SaidCase.all(in: SaidLinesSentences.writtenFirst)
            + SaidCase.all(in: SaidLinesSentences.foundLater))
    func givesTheWantedLines(said: SaidCase) {
        #expect(said.given == said.wanted)
    }

    // ADR 0020 D8
    @Test("keeps the clearest lines of a long call, in the order they were said")
    func keepsTheClearest() {
        let clear = "I will send you the plans on Monday."
        let faint = "I will send you the plans."
        let turns = [clear, faint, clear, clear, faint, clear, faint, clear, clear].map {
            SaidLines.Turn(speaker: 0, text: $0)
        }
        #expect(SaidLines.picks(inCall: turns, atMost: 20).map(\.turn) == Array(0..<9))
        #expect(SaidLines.picks(inCall: turns).map(\.turn) == [0, 2, 3, 5, 7, 8])
        #expect(SaidLines.picks(inCall: turns, atMost: 2).map(\.turn) == [0, 2])
        #expect(SaidLines.picks(inCall: turns, atMost: 0).isEmpty)
    }

    // ADR 0020 D2
    @Test("points at the sentence in the text as it was written")
    func pointsAtTheText() throws {
        let text =
            "Caf\u{E9} \u{1F389}! Okay, I\u{2019}ll send you the menu tomorrow. Bye \u{1F44B}"
        let pick = try #require(SaidLines.picks(inTake: text).first)
        #expect(text[pick.range] == "I\u{2019}ll send you the menu tomorrow.")
    }

    @Test("gives nothing for nothing", arguments: ["", " \n", "...", "?", "Um."])
    func givesNothingForNothing(text: String) {
        let turns = [SaidLines.Turn(speaker: 0, text: text), .init(speaker: 1, text: text)]
        #expect(SaidLines.picks(inCall: turns).isEmpty)
        #expect(SaidLines.picks(inTake: text).isEmpty)
        #expect(SaidLines.picks(inCall: []).isEmpty)
    }
}

struct SaidCase: Sendable, CustomTestStringConvertible {
    struct Line: Sendable, Equatable {
        let turn: Int
        let kind: SaidLines.Kind
        let text: String
    }

    private(set) var isTake = false
    private(set) var turns: [SaidLines.Turn] = []
    private(set) var wanted: [Line] = []

    var testDescription: String { turns.map(\.text).joined(separator: " / ") }

    var given: [Line] {
        let picks =
            isTake ? SaidLines.picks(inTake: turns[0].text) : SaidLines.picks(inCall: turns)
        return picks.map {
            Line(turn: $0.turn, kind: $0.kind, text: String(turns[$0.turn].text[$0.range]))
        }
    }

    static func all(in table: String) -> [SaidCase] {
        var cases = [SaidCase()]
        for line in table.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty || line.hasPrefix("take: ") { cases.append(SaidCase()) }
            guard let gap = line.firstIndex(of: " ") else { continue }
            cases[cases.count - 1].read(line[..<gap], String(line[gap...].dropFirst()))
        }
        return cases.filter { !$0.turns.isEmpty }
    }

    private mutating func read(_ mark: Substring, _ rest: String) {
        switch mark {
        case "#", "?":
            return
        case "take:":
            isTake = true
            turns.append(SaidLines.Turn(speaker: 0, text: rest))
        case "=":
            let kinds: [String: SaidLines.Kind] = [
                "will": .willDo, "decided": .decided, "open": .leftOpen,
            ]
            let parts = rest.split(separator: " | ").map(String.init)
            guard parts.count == 2, let kind = kinds[parts[0]] else {
                preconditionFailure("not a line of the table: \(rest)")
            }
            let turn = turns.lastIndex { $0.text.contains(parts[1]) }
            wanted.append(Line(turn: turn ?? 0, kind: kind, text: parts[1]))
        default:
            turns.append(SaidLines.Turn(speaker: Int(mark.dropLast()) ?? 0, text: rest))
        }
    }
}
