import AwaazWriting
import Foundation

// ADR 0011 D406
nonisolated struct LineSaid: Identifiable, Equatable {
    enum Kind: String, CaseIterable, Equatable {
        case decided
        case will
        case open

        var title: String {
            switch self {
            case .decided: "Decided"
            case .will: "Will do"
            case .open: "Left open"
            }
        }
    }

    let turn: Int64
    // ADR 0011 D407
    let line: Int64
    let order: Int
    let person: Int
    let kind: Kind
    let text: String

    var id: String { "\(line):\(order)" }

    // ADR 0011 D406
    static func picked(from turns: [LineCall.Turn]) -> [LineSaid] {
        let speeches = Speech.joined(turns)
        let heard = speeches.map { SaidLines.Turn(speaker: $0.person, text: $0.text) }
        return lines(SaidLines.picks(inCall: heard), of: speeches)
    }

    static func picked(from row: HistoryRow) -> [LineSaid] {
        lines(
            SaidLines.picks(inTake: row.finalText), of: Speech.joined([LineCall.Turn(row)]))
    }

    private static func lines(_ picks: [SaidLines.Pick], of speeches: [Speech]) -> [LineSaid] {
        picks.reduce(into: []) { lines, pick in
            let speech = speeches[pick.turn]
            let place = speech.place(of: pick.range.lowerBound)
            lines.append(
                LineSaid(
                    turn: place.turn, line: place.line,
                    order: lines.count { $0.line == place.line }, person: speech.person,
                    kind: Kind(pick.kind), text: String(speech.text[pick.range])))
        }
    }

    // ADR 0011 D406
    private struct Speech {
        let person: Int
        var text: String
        var starts: [Start]

        struct Start {
            let turn: Int64
            let line: Int64
            let at: Int
        }

        static func joined(_ turns: [LineCall.Turn]) -> [Speech] {
            turns.reduce(into: []) { speeches, turn in
                if let last = speeches.last, last.person == turn.person {
                    speeches[speeches.count - 1].starts += starts(of: turn, at: last.text.count + 1)
                    speeches[speeches.count - 1].text += " " + turn.text
                } else {
                    speeches.append(
                        Speech(
                            person: turn.person, text: turn.text, starts: starts(of: turn, at: 0)))
                }
            }
        }

        private static func starts(of turn: LineCall.Turn, at: Int) -> [Start] {
            turn.lines.isEmpty
                ? [Start(turn: turn.id, line: turn.id, at: at)]
                : turn.lines.map { Start(turn: turn.id, line: $0.id, at: at + $0.at) }
        }

        func place(of index: String.Index) -> (turn: Int64, line: Int64) {
            let offset = text.distance(from: text.startIndex, to: index)
            let start = starts.last { $0.at <= offset }
            return (start?.turn ?? 0, start?.line ?? 0)
        }
    }
}

nonisolated extension LineSaid.Kind {
    fileprivate init(_ kind: SaidLines.Kind) {
        self =
            switch kind {
            case .willDo: .will
            case .decided: .decided
            case .leftOpen: .open
            }
    }
}
