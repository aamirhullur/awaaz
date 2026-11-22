// ADR 0009 D75
struct FixAlignment {
    // ADR 0009 D76
    struct Word: Equatable {
        let text: String
        let range: Range<Int>
    }

    // ADR 0009 D77
    struct Hunk: Equatable {
        let before: Range<Int>
        let after: Range<Int>
    }

    // ADR 0009 D78
    static let mostCells = 1_000_000

    static func words(in text: String) -> [Word] {
        var words: [Word] = []
        var offset = 0
        for token in TextToken.tokenize(text[...]) {
            let length = token.text.utf16.count
            if token.isWord {
                words.append(Word(text: String(token.text), range: offset..<(offset + length)))
            }
            offset += length
        }
        return words
    }

    // ADR 0009 D79
    static func hunks(_ before: [String], _ after: [String]) -> [Hunk]? {
        var prefix = 0
        while prefix < before.count, prefix < after.count, before[prefix] == after[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < before.count - prefix, suffix < after.count - prefix,
            before[before.count - 1 - suffix] == after[after.count - 1 - suffix]
        {
            suffix += 1
        }
        let old = Array(before[prefix..<(before.count - suffix)])
        let new = Array(after[prefix..<(after.count - suffix)])
        guard !old.isEmpty || !new.isEmpty else { return [] }
        guard (old.count + 1) * (new.count + 1) <= mostCells else { return nil }
        var lengths = Array(
            repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in stride(from: old.count - 1, through: 0, by: -1) {
            for j in stride(from: new.count - 1, through: 0, by: -1) {
                lengths[i][j] =
                    old[i] == new[j]
                    ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var hunks: [Hunk] = []
        var i = 0
        var j = 0
        var start: (Int, Int)?
        func close() {
            if let (oldStart, newStart) = start {
                hunks.append(
                    Hunk(
                        before: (prefix + oldStart)..<(prefix + i),
                        after: (prefix + newStart)..<(prefix + j)))
                start = nil
            }
        }
        while i < old.count || j < new.count {
            if i < old.count, j < new.count, old[i] == new[j] {
                close()
                i += 1
                j += 1
            } else {
                if start == nil { start = (i, j) }
                if j < new.count, i == old.count || lengths[i][j + 1] >= lengths[i + 1][j] {
                    j += 1
                } else {
                    i += 1
                }
            }
        }
        close()
        return hunks
    }

    // ADR 0009 D80
    static func sameWords(_ before: [String], _ after: [String]) -> Bool {
        let plainBefore = plain(before)
        let plainAfter = plain(after)
        if plainBefore == plainAfter { return true }
        for ending in ["s", "es"] {
            if plainBefore.count >= 2, plainBefore + ending == plainAfter { return true }
            if plainAfter.count >= 2, plainAfter + ending == plainBefore { return true }
        }
        return expanded(before) == expanded(after)
    }

    static func caseOnly(_ before: [String], _ after: [String]) -> Bool {
        plain(before) != plain(after) && plain(before).lowercased() == plain(after).lowercased()
    }

    private static func plain(_ words: [String]) -> String {
        words.joined().filter { $0 != "'" }
    }

    private static func expanded(_ words: [String]) -> String {
        words.map(expansion).joined().filter { $0 != "'" && $0 != " " }
    }

    // ADR 0009 D81
    private static func expansion(of word: String) -> String {
        let lowered = word.lowercased()
        var expanded = specialContractions[lowered]
        if expanded == nil {
            for (ending, written) in contractionEndings where lowered.hasSuffix(ending) {
                expanded = word.dropLast(ending.count) + written
                break
            }
        }
        guard let expanded else { return word }
        guard word.first?.isUppercase == true, expanded.first?.isUppercase == false else {
            return expanded
        }
        return expanded.prefix(1).uppercased() + expanded.dropFirst()
    }

    private static let specialContractions = [
        "won't": "will not", "can't": "can not", "shan't": "shall not", "ain't": "is not",
        "cannot": "can not",
    ]

    private static let contractionEndings = [
        ("n't", " not"), ("'re", " are"), ("'ve", " have"), ("'ll", " will"), ("'d", " would"),
        ("'m", " am"), ("'s", " is"),
    ]
}
