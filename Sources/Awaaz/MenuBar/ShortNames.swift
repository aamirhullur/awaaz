import Foundation

// ADR 0011 D389
/// The names the meeting panel shows: each person's first name, with their last name's initial when another person on the call shares it, and the whole name when even that is shared.
nonisolated struct ShortNames: Equatable {
    private let short: [String: String]

    init(_ names: some Sequence<String>) {
        let names = Set(names)
        func words(_ name: String) -> [Substring] {
            name.split(whereSeparator: \.isWhitespace)
        }
        func first(_ name: String) -> String {
            words(name).first.map(String.init) ?? name
        }
        func initialed(_ name: String) -> String {
            let parts = words(name)
            guard parts.count > 1, let initial = parts.last?.first else { return name }
            return "\(parts[0]) \(initial)."
        }
        let firsts = Dictionary(grouping: names, by: first)
        var short: [String: String] = [:]
        for (firstName, sharing) in firsts {
            guard sharing.count > 1 else {
                short[sharing[0]] = firstName
                continue
            }
            let initials = Dictionary(grouping: sharing, by: initialed)
            for (initial, alike) in initials {
                for name in alike { short[name] = alike.count > 1 ? name : initial }
            }
        }
        self.short = short
    }

    subscript(_ name: String) -> String {
        short[name] ?? name
    }
}
