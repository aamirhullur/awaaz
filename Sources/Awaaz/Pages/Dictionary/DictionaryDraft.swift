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

    init(kind: Kind) {
        self.kind = kind
        original = nil
        heard = ""
        written = ""
    }

    init(kind: Kind, editing row: DictionaryRow) {
        self.kind = kind
        original = row
        heard = kind == .replacement && row.isWord ? "" : row.heard
        written = row.written
    }

    var row: DictionaryRow {
        let heard = Self.trimmed(heard)
        let written = Self.trimmed(written)
        guard kind == .replacement else { return DictionaryRow(heard: heard, written: written) }
        return DictionaryRow(
            heard: heard.isEmpty ? written : heard, written: written.isEmpty ? heard : written)
    }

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
