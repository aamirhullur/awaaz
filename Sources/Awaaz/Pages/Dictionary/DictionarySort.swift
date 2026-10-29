import AwaazCore
import Foundation

/// The order of the Dictionary's lists: by the heard side, by when a row was added, or by how
/// many takes it changed. The one picked is remembered across launches.
enum DictionarySort: String, CaseIterable {
    case name
    case newest
    case mostUsed

    /// The order with nothing remembered, and the one a list without the date or the count
    /// another sort needs falls back to.
    static let fresh = DictionarySort.name

    /// The sort's name on its button and in its menu.
    var title: String {
        switch self {
        case .name: "A to Z"
        case .newest: "Newest added"
        case .mostUsed: "Most used"
        }
    }

    /// The sort stored in `defaults`, or A to Z when nothing valid is stored.
    static func load(from defaults: UserDefaults) -> DictionarySort {
        defaults.string(forKey: SettingsKey.dictionarySort).flatMap(DictionarySort.init) ?? fresh
    }

    /// Remembers this sort in `defaults`.
    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: SettingsKey.dictionarySort)
    }

    /// `rows`, given A to Z, in this order. Newest first goes by when a row was added and most
    /// used by how many takes it changed; a row without the date or the count, as a word is,
    /// comes after those with one, and rows that tie stay A to Z.
    func ordered(_ rows: [DictionaryRow]) -> [DictionaryRow] {
        switch self {
        case .name: rows
        case .newest: Self.descending(rows) { $0.history?.createdAt }
        case .mostUsed: Self.descending(rows) { $0.history?.firedCount }
        }
    }

    /// `pairs`, given A to Z, in this order: newest first by when a pair went on Never learn,
    /// one without a date last. A pair has no count, so most used leaves them A to Z.
    func ordered(_ pairs: [NeverLearnPair]) -> [NeverLearnPair] {
        switch self {
        case .name, .mostUsed: pairs
        case .newest: Self.descending(pairs) { $0.at }
        }
    }

    /// `elements` with the largest key first and those without a key last, ties as given.
    private static func descending<Element, Key: Comparable>(
        _ elements: [Element], by key: (Element) -> Key?
    ) -> [Element] {
        elements.enumerated()
            .map { (offset: $0.offset, element: $0.element, key: key($0.element)) }
            .sorted { lhs, rhs in
                switch (lhs.key, rhs.key) {
                case (let left?, let right?) where left != right: left > right
                case (_?, nil): true
                case (nil, _?): false
                default: lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }
}
