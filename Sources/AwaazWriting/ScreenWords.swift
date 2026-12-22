import Foundation

// ADR 0008 D115
/// The words a take may write that it found on screen: the names and uncommon words in the front window when the take started.
public struct ScreenWords: Sendable, Equatable {
    // ADR 0008 D114
    /// The most words kept, the most frequent first.
    public static let mostWords = 300
    // ADR 0008 D69
    static let fewestLetters = 4
    // ADR 0008 D70
    static let nameUses = 2

    /// The words a take may write, as the screen spells them, the most frequent first.
    public let names: [String]
    // ADR 0017 D25
    /// The words of the names given outright, as given and common ones included: a meeting's roster.
    public let known: [String]
    // ADR 0008 D71
    let seen: [String: Int]
    // ADR 0008 D156
    /// The everyday words the screen writes as names, which `names` leaves out unless one is also given outright.
    let everydayNames: [String]
    // ADR 0008 D157
    /// The words, lowercase, that stand as names: written with a capital inside a sentence at least twice, or given outright.
    let standing: Set<String>

    /// No words, as for a take whose screen could not be read.
    public init() {
        names = []
        known = []
        seen = [:]
        everydayNames = []
        standing = []
    }

    /// The words worth keeping from `text`, the front window's text with a line break between separate pieces of it.
    public init(text: String) {
        var seen: [String: Int] = [:]
        var counts: [String: Int] = [:]
        var spelled: [String: String] = [:]
        // ADR 0008 D72
        var named: [String: String] = [:]
        var insideSentence: [String: Int] = [:]
        var asName: [String: Int] = [:]
        var asWord: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            var afterLowercase = false
            for token in TextToken.tokenize(line) {
                guard token.isWord else {
                    if token.text.contains(where: { ".!?:;".contains($0) }) {
                        afterLowercase = false
                    }
                    continue
                }
                let word = Self.withoutPossessive(token.text)
                let follows = afterLowercase
                afterLowercase = word.first?.isLowercase == true
                guard word.allSatisfy(\.isLetter), word.count >= Self.fewestLetters,
                    word.contains(where: \.isLowercase)
                else { continue }
                let lowered = word.lowercased()
                seen[lowered, default: 0] += 1
                if follows, word.first?.isUppercase == true {
                    insideSentence[lowered, default: 0] += 1
                    if named[lowered] == nil { named[lowered] = String(word) }
                }
                if CommonWords.contains(lowered) {
                    if word == lowered {
                        asWord[lowered, default: 0] += 1
                    } else if follows {
                        asName[lowered, default: 0] += 1
                    } else {
                        continue
                    }
                }
                counts[lowered, default: 0] += 1
                if spelled[lowered] == nil { spelled[lowered] = String(word) }
            }
        }
        let kept = counts.keys.filter { word in
            (!CommonWords.contains(word) && !Self.isInflected(word))
                || Self.standsAsName(
                    asName: asName[word, default: 0], asWord: asWord[word, default: 0])
        }
        let spelling = { (word: String) in named[word] ?? spelled[word] }
        names = kept.filter { !EverydayWords.contains($0) }
            .sorted { (counts[$0]!, $1) > (counts[$1]!, $0) }
            .prefix(Self.mostWords).compactMap(spelling)
        known = []
        self.seen = seen
        everydayNames = kept.filter(EverydayWords.contains).sorted().compactMap(spelling)
        standing = Set(insideSentence.filter { $0.value >= Self.nameUses }.keys)
    }

    // ADR 0017 D25
    /// `screen`'s words with the names given outright, such as a call's attendees: each word of them is known, and one that is not common English, or that the screen writes as a name, is also kept ahead of the screen's.
    public init(known names: [String], adding screen: ScreenWords = ScreenWords()) {
        var known = screen.known
        for name in names {
            for token in TextToken.tokenize(name[...]) where token.isWord {
                let word = String(Self.withoutPossessive(token.text))
                guard word.contains(where: \.isLetter),
                    !known.contains(where: { $0.lowercased() == word.lowercased() })
                else { continue }
                known.append(word)
            }
        }
        // ADR 0008 D156
        let everyday = Set(screen.everydayNames.map { $0.lowercased() })
        let given = known.filter {
            let word = $0.lowercased()
            return !CommonWords.contains(word) || everyday.contains(word)
        }
        let added = Set(given.map { $0.lowercased() })
        var seen = screen.seen
        for word in added { seen[word, default: 0] += 1 }
        self.names = given + screen.names.filter { !added.contains($0.lowercased()) }
        self.known = known
        self.seen = seen
        everydayNames = screen.everydayNames
        standing = screen.standing.union(added)
    }

    /// Whether the screen gave nothing to write.
    public var isEmpty: Bool { names.isEmpty && everydayNames.isEmpty }

    // ADR 0008 D73
    static func standsAsName(asName: Int, asWord: Int) -> Bool {
        asName >= nameUses && asName > asWord
    }

    // ADR 0008 D74
    static func isInflected(_ word: String) -> Bool {
        ["s", "es", "ed", "ing", "er", "ly"].contains { ending in
            word.hasSuffix(ending) && word.count - ending.count >= 3
                && CommonWords.contains(String(word.dropLast(ending.count)))
        }
    }

    private static func withoutPossessive(_ word: Substring) -> Substring {
        guard word.count > 3, word.lowercased().hasSuffix("'s") else { return word }
        return word.dropLast(2)
    }
}
