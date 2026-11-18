import AwaazStore
import Foundation

/// One row of a Dictionary table: what is heard or said, and what is written for it.
struct DictionaryRow: Identifiable, Hashable {
    /// Where a Replacements row came from and how it has fared, for its Added and Fired columns.
    struct History: Hashable {
        let origin: ReplacementOrigin
        /// When it was added; nil for a row saved before awaaz kept track.
        let createdAt: Date?
        /// The app the fix that taught a learned row was made in.
        let appName: String?
        /// How many times it changed a take's text; nil for a word, which keeps no count.
        let firedCount: Int?
    }

    let heard: String
    let written: String
    /// Nil for a snippet, a row as edited, and a word saved before awaaz kept track.
    var history: History?

    /// A word that only needs to be known: a replacement whose two sides match.
    var isWord: Bool {
        heard == written
    }

    /// Whether awaaz learned the row from a fix, rather than the person typing it.
    var isLearned: Bool {
        history?.origin == .learned
    }

    /// Unique across the table even when a word and a replacement share their heard side.
    var id: String {
        (isWord ? "word:" : "replacement:") + heard
    }

    /// Whether `other` reads the same, whatever either's history.
    func hasSameSides(as other: DictionaryRow?) -> Bool {
        heard == other?.heard && written == other?.written
    }

    /// Whether either side contains `query`, ignoring case and diacritics; an empty query
    /// matches every row.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return heard.localizedStandardContains(query) || written.localizedStandardContains(query)
    }
}
