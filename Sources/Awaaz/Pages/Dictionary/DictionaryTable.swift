import SwiftUI

struct DictionaryTable: View {
    let title: String
    let heardTitle: String
    let writtenTitle: String
    let rows: [DictionaryRow]
    let footnote: String?
    var readsWords = true
    var showsHistory = false
    let identifier: String
    let emptyTitle: String
    let emptyMessage: String
    let edit: (DictionaryRow) -> Void
    let remove: (DictionaryRow) -> Void
    let reveal: (DictionaryRow.ID) -> Void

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
            rowKey: \.id,
            reveal: reveal)
    }

    private func source(_ row: DictionaryRow) -> DictionaryListRow.Trailing? {
        guard showsHistory else { return nil }
        let text = DictionaryRows.source(row) ?? ""
        let fired = DictionaryRows.fired(row)
        return .init(
            text: text, help: fired.map { "\(text). \($0)." } ?? text,
            emphasized: row.isLearned)
    }
}
