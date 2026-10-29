import SwiftUI

/// The Replacements or the Snippets list: a `DictionaryList` of stored rows. A word, a
/// replacement whose sides match, reads Any spelling on its heard side. With `showsHistory`, as
/// Replacements has it, the Source column follows, a learned row's a step brighter with how many
/// takes it changed as its help, and Remove on a learned row puts its pair on Never learn.
/// Adding and editing go through `DictionaryWordSheet`, which the page presents.
struct DictionaryTable: View {
    let title: String
    let heardTitle: String
    let writtenTitle: String
    let rows: [DictionaryRow]
    let footnote: String?
    /// Whether a row whose sides match reads Any spelling, as a word does.
    var readsWords = true
    /// Whether the rows' history shows: Source, and Remove on a learned row.
    var showsHistory = false
    /// The list's accessibility identifier.
    let identifier: String
    let emptyTitle: String
    let emptyMessage: String
    /// Opens the edit sheet on a row.
    let edit: (DictionaryRow) -> Void
    /// Removes a row: a learned one onto Never learn.
    let remove: (DictionaryRow) -> Void

    var body: some View {
        DictionaryList(
            title: title, footnote: footnote,
            columns: .init(
                heard: heardTitle, written: writtenTitle,
                trailing: showsHistory ? "Source" : nil),
            items: rows, identifier: identifier, emptyTitle: emptyTitle,
            emptyMessage: emptyMessage,
            pair: { row in (readsWords && row.isWord ? nil : row.heard, row.written) },
            trailing: source,
            edit: edit,
            removal: { row in
                showsHistory && row.isLearned
                    ? ("Remove and Never Learn", "Remove it, and never learn this pair again")
                    : ("Remove", "Remove it from the dictionary")
            },
            remove: remove,
            rowKey: \.id)
    }

    /// How the row got there, with how many takes it changed as its help.
    private func source(_ row: DictionaryRow) -> DictionaryListRow.Trailing? {
        guard showsHistory else { return nil }
        let text = DictionaryRows.source(row) ?? ""
        let fired = DictionaryRows.fired(row)
        return .init(
            text: text, help: fired.map { "\(text). \($0)." } ?? text,
            emphasized: row.isLearned)
    }
}
