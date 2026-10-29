import AwaazCore
import SwiftUI

/// The Never learn list: the heard and written pairs learning from fixes never turns into a rule
/// again, marked as the Dictionary marks them, and why. Remove takes a pair off, so it can be
/// learned again; adding the pair by hand takes it off too, in the store.
struct NeverLearnTable: View {
    /// A pair as the list shows it.
    struct Line: Identifiable {
        let pair: NeverLearnPair

        var id: NeverLearnPair { pair }
    }

    let pairs: [NeverLearnPair]
    let remove: (NeverLearnPair) -> Void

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
            rowKey: { line in "\(line.pair.heard).\(line.pair.written)" })
    }
}
