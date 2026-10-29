/// The words of a region of text before and after the person edited it, lined up word by word,
/// never character by character, and the runs of words that differ.
struct FixAlignment {
    /// One word of a text and where it sits, in UTF-16 code units.
    struct Word: Equatable {
        let text: String
        let range: Range<Int>
    }

    /// One run of words that differ: the words of the text before in `before`, and of the text
    /// after in `after`, either possibly empty. Unchanged words or the edge of the text lie on
    /// both sides of it.
    struct Hunk: Equatable {
        let before: Range<Int>
        let after: Range<Int>
    }

    /// The most cells the word-by-word comparison fills; past it the edit rewrote too much to be
    /// a fix, and comparing would only cost time.
    static let mostCells = 1_000_000

    /// The words of `text`, as the shaping passes split them.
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

    /// The runs of words that differ between `before` and `after`, in order, from a longest common
    /// subsequence of equal words; nil when the middle that differs is too long to compare.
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
        // lengths[i][j]: the longest common subsequence of old[i...] and new[j...].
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

    /// Whether `before` and `after` say the same words, apart from punctuation, spacing, a
    /// contraction, hyphenation, a possessive or a plural: "its" and "it's", "it is" and "it's",
    /// "e-mail" and "email", "cache" and "caches", "Edne" and "Edne's".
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

    /// Whether `before` and `after` differ only in case.
    static func caseOnly(_ before: [String], _ after: [String]) -> Bool {
        plain(before) != plain(after) && plain(before).lowercased() == plain(after).lowercased()
    }

    /// The words run together without apostrophes.
    private static func plain(_ words: [String]) -> String {
        words.joined().filter { $0 != "'" }
    }

    /// The words with contractions written out, run together without apostrophes.
    private static func expanded(_ words: [String]) -> String {
        words.map(expansion).joined().filter { $0 != "'" && $0 != " " }
    }

    /// A contraction written out, "don't" as "do not" and "Won't" as "Will not"; any other word
    /// as it is. Case is kept, so a contraction never hides a change of case.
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
