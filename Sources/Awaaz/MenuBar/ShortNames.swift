import Foundation

// ADR 0011 D397
nonisolated struct ShortNames: Equatable {
    private let short: [String: String]

    init(_ names: some Sequence<String>) {
        let names = Set(names)
        let firsts = Dictionary(grouping: names, by: Self.first)
        let initials = Dictionary(grouping: names, by: Self.initialed)
        short = Dictionary(
            uniqueKeysWithValues: names.map { name -> (String, String) in
                let first = Self.first(name)
                let initialed = Self.initialed(name)
                if firsts[first]?.count == 1 { return (name, first) }
                return (name, initials[initialed]?.count == 1 ? initialed : name)
            })
    }

    private static func first(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
    }

    private static func initialed(_ name: String) -> String {
        let parts = name.split(whereSeparator: \.isWhitespace)
        guard parts.count > 1, let initial = parts.last?.first else { return name }
        return "\(parts[0]) \(initial)."
    }

    subscript(_ name: String) -> String {
        short[name] ?? name
    }
}
