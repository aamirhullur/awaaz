import Foundation

/// What the Add a word and Edit sheets hold: the two fields, the row they edit if any, and what
/// saving them would do. A replacement needs one side: Written as alone is a word to know in any
/// spelling, Heard alone is the same word; both make a replacement. A snippet needs both.
struct DictionaryDraft: Equatable {
    /// Which table the draft saves into.
    enum Kind: Equatable {
        case replacement
        case snippet
    }

    /// Why the draft cannot be saved yet.
    enum Problem: Equatable, Error {
        /// Nothing typed, or a snippet with one side.
        case incomplete
        /// An edit that changes nothing.
        case unchanged
        /// Another row already has this heard or said side.
        case taken(String)

        /// The line the sheet shows under the fields; nil when the disabled button says enough.
        var message: String? {
            switch self {
            case .incomplete, .unchanged: nil
            case .taken(let heard): DictionaryRows.Taken(heard: heard).message
            }
        }
    }

    let kind: Kind
    /// The stored row being edited; nil for a new one.
    let original: DictionaryRow?
    var heard: String
    var written: String

    /// A new, empty draft.
    init(kind: Kind) {
        self.kind = kind
        original = nil
        heard = ""
        written = ""
    }

    /// A draft of a stored row; a word's heard side starts empty, as it reads Any spelling.
    init(kind: Kind, editing row: DictionaryRow) {
        self.kind = kind
        original = row
        heard = kind == .replacement && row.isWord ? "" : row.heard
        written = row.written
    }

    /// The row the fields make: for a replacement, an empty side takes the other, so either
    /// alone is a word.
    var row: DictionaryRow {
        let heard = Self.trimmed(heard)
        let written = Self.trimmed(written)
        guard kind == .replacement else { return DictionaryRow(heard: heard, written: written) }
        return DictionaryRow(
            heard: heard.isEmpty ? written : heard, written: written.isEmpty ? heard : written)
    }

    /// The pair the sheet previews: the heard side struck in amber, nil for Any spelling, then
    /// the written side in blue; nil while there is nothing to show.
    var preview: (heard: String?, written: String)? {
        let row = row
        guard !row.written.isEmpty else { return nil }
        switch kind {
        case .replacement:
            return (row.isWord ? nil : row.heard, row.written)
        case .snippet:
            return (row.heard.isEmpty ? nil : row.heard, row.written)
        }
    }

    /// The store changes saving the draft takes among `rows`, the table as stored, or why it
    /// cannot be saved.
    func edits(among rows: [DictionaryRow]) -> Result<[DictionaryRows.Edit], Problem> {
        let row = row
        guard !row.heard.isEmpty, !row.written.isEmpty else { return .failure(.incomplete) }
        do {
            let edits =
                switch kind {
                case .replacement:
                    try DictionaryRows.replacementEdits(from: original, to: row, among: rows)
                case .snippet:
                    try DictionaryRows.snippetEdits(from: original, to: row, among: rows)
                }
            return edits.isEmpty ? .failure(.unchanged) : .success(edits)
        } catch {
            return .failure(.taken(error.heard))
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
