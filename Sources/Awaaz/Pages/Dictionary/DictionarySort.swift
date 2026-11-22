import AwaazCore
import Foundation

enum DictionarySort: String, CaseIterable {
    case name
    case newest
    case mostUsed

    static let fresh = DictionarySort.name

    var title: String {
        switch self {
        case .name: "A to Z"
        case .newest: "Newest added"
        case .mostUsed: "Most used"
        }
    }

    static func load(from defaults: UserDefaults) -> DictionarySort {
        defaults.string(forKey: SettingsKey.dictionarySort).flatMap(DictionarySort.init) ?? fresh
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: SettingsKey.dictionarySort)
    }

    func ordered(_ rows: [DictionaryRow]) -> [DictionaryRow] {
        switch self {
        case .name: rows
        case .newest: Self.descending(rows) { $0.history?.createdAt }
        case .mostUsed: Self.descending(rows) { $0.history?.firedCount }
        }
    }

    func ordered(_ pairs: [NeverLearnPair]) -> [NeverLearnPair] {
        switch self {
        case .name, .mostUsed: pairs
        case .newest: Self.descending(pairs) { $0.at }
        }
    }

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
