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
    let order: Int
    let person: Int
    let kind: Kind
    let text: String

    var id: String { "\(turn):\(order)" }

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
            let turn = speech.turn(at: pick.range.lowerBound)
            lines.append(
                LineSaid(
                    turn: turn, order: lines.count { $0.turn == turn }, person: speech.person,
                    kind: Kind(pick.kind), text: String(speech.text[pick.range])))
        }
    }

    // ADR 0011 D406
    private struct Speech {
        let person: Int
        var text: String
        var starts: [(turn: Int64, at: Int)]

        static func joined(_ turns: [LineCall.Turn]) -> [Speech] {
            turns.reduce(into: []) { speeches, turn in
                if let last = speeches.last, last.person == turn.person {
                    speeches[speeches.count - 1].starts.append((turn.id, last.text.count + 1))
                    speeches[speeches.count - 1].text += " " + turn.text
                } else {
                    speeches.append(
                        Speech(person: turn.person, text: turn.text, starts: [(turn.id, 0)]))
                }
            }
        }

        func turn(at index: String.Index) -> Int64 {
            let offset = text.distance(from: text.startIndex, to: index)
            return starts.last { $0.at <= offset }?.turn ?? 0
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
