import Foundation

// ADR 0011 D406
struct LineSaid: Identifiable, Equatable {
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
    let person: Int
    let kind: Kind
    let text: String

    var id: Int64 { turn }

    static func picked(from turns: [LineCall.Turn]) -> [LineSaid] { [] }
}
