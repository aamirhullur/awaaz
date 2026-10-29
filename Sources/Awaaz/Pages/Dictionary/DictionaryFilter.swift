import Foundation

/// The choice in force in the Dictionary header's filter, over the Replacements rows of All and
/// Learned: every row, the words, the replacements, or the rows that have changed no take yet.
enum DictionaryFilter: Hashable, CaseIterable {
    case all
    /// Rows whose two sides match.
    case words
    /// Rows that write something other than what is heard.
    case replacements
    /// Rules that have not changed a take; a word has no count and is never one.
    case unused

    /// Whether `row` passes the filter.
    func admits(_ row: DictionaryRow) -> Bool {
        switch self {
        case .all: true
        case .words: row.isWord
        case .replacements: !row.isWord
        case .unused: row.history?.firedCount == 0
        }
    }

    /// The filter's part of its menu item's identifier.
    var accessibilityKey: String {
        switch self {
        case .all: "all"
        case .words: "words"
        case .replacements: "replacements"
        case .unused: "unused"
        }
    }

    var title: String {
        switch self {
        case .all: "All kinds"
        case .words: "Words"
        case .replacements: "Replacements"
        case .unused: "Never used"
        }
    }

    /// The choice in the header's filter menu: All kinds, or the title with its count.
    func menuTitle(count: Int) -> String {
        self == .all ? title : "\(title) (\(count.formatted()))"
    }
}
