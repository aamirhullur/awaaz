import AwaazCore
import SwiftUI

// ADR 0009 D61
struct NeverLearnTable: View {
    struct Line: Identifiable {
        let pair: NeverLearnPair

        // ADR 0011 D204
        var id: String { "\(pair.heard)\n\(pair.written)" }
    }

    let pairs: [NeverLearnPair]
    let remove: (NeverLearnPair) -> Void
    let reveal: (Line.ID) -> Void

    var body: some View {
        DictionaryList(
            title: "Never learn",
            footnote: "Adding the pair yourself, here or with Always write as, takes it off.",
            columns: .init(heard: "Heard", written: "Never change to", trailing: "Why"),
            items: pairs.map(Line.init), identifier: "dictionary.neverLearn",
            emptyTitle: "Nothing on Never learn",
            emptyMessage: "A learned word you remove, or undo twice, waits here.",
            pair: { line in (line.pair.heard, line.pair.written) },
            trailing: { line in .init(text: DictionaryRows.why(line.pair)) },
            edit: nil,
            removal: { _ in ("Remove", "Remove the pair, so it can be learned again") },
            remove: { line in remove(line.pair) },
            rowKey: { line in "\(line.pair.heard).\(line.pair.written)" },
            reveal: reveal)
    }
}
