import Foundation

// ADR 0008 D5
struct DictionaryDraft: Equatable {
    enum Kind: Equatable {
        case replacement
        case snippet
    }

    enum Problem: Equatable, Error {
        case incomplete
        case unchanged
        case taken(String)

        var message: String? {
            switch self {
            case .incomplete, .unchanged: nil
            case .taken(let heard): DictionaryRows.Taken(heard: heard).message
            }
        }
    }

    let kind: Kind
    let original: DictionaryRow?
    var heard: String
    var written: String

    init(kind: Kind, editing row: DictionaryRow? = nil) {
        self.kind = kind
        original = row
        heard = kind == .replacement && row?.isWord == true ? "" : row?.heard ?? ""
        written = row?.written ?? ""
    }

    private var row: DictionaryRow {
        let row = DictionaryRow(heard: heard, written: written).trimmed
        guard kind == .replacement else { return row }
        return DictionaryRow(
            heard: row.heard.isEmpty ? row.written : row.heard,
            written: row.written.isEmpty ? row.heard : row.written)
    }

    var preview: (heard: String?, written: String)? {
        let row = row
        guard !row.written.isEmpty else { return nil }
        let isAnySpelling = kind == .replacement ? row.isWord : row.heard.isEmpty
        return (isAnySpelling ? nil : row.heard, row.written)
    }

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
}
