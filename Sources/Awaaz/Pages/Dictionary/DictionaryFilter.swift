import Foundation

enum DictionaryFilter: Hashable, CaseIterable {
    case all
    case words
    case replacements
    case unused

    func admits(_ row: DictionaryRow) -> Bool {
        switch self {
        case .all: true
        case .words: row.isWord
        case .replacements: !row.isWord
        case .unused: row.history?.firedCount == 0
        }
    }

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

    func menuTitle(count: Int) -> String {
        self == .all ? title : "\(title) (\(count.formatted()))"
    }
}
