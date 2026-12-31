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
    let everydayNames: [String]
    // ADR 0008 D157
    let standing: Set<String>

    /// The words worth keeping from `text`, the front window's text with a line break between separate pieces of it; none, as for a take whose screen could not be read, without it.
    public init(text: String = "") {
        var uses: [String: Uses] = [:]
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
                uses[lowered, default: Uses()]
                    .add(word, insideSentence: follows, isCommon: CommonWords.contains(lowered))
            }
        }
        let kept = uses.filter { word, use in
            use.count > 0
                && ((!CommonWords.contains(word) && !Self.isInflected(word))
                    || use.standsAsName)
        }
        names = kept.filter { !EverydayWords.contains($0.key) }
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .prefix(Self.mostWords).map(\.value.spelling)
        known = []
        seen = uses.mapValues(\.seen)
        everydayNames = kept.filter { EverydayWords.contains($0.key) }
            .sorted { $0.key < $1.key }.map(\.value.spelling)
        standing = Set(uses.filter { $0.value.insideSentence >= Self.nameUses }.keys)
    }

    private struct Uses {
        var seen = 0
        var count = 0
        var insideSentence = 0
        var asName = 0
        var asWord = 0
        var spelled: Substring?
        // ADR 0008 D72
        var named: Substring?

        // ADR 0008 D73
        var standsAsName: Bool { asName >= ScreenWords.nameUses && asName > asWord }
        var spelling: String { String(named ?? spelled ?? "") }

        mutating func add(_ word: Substring, insideSentence follows: Bool, isCommon: Bool) {
            seen += 1
            let isCapitalized = word.first?.isUppercase == true
            if follows, isCapitalized {
                insideSentence += 1
                named = named ?? word
            }
            if isCommon {
                if word.allSatisfy(\.isLowercase) {
                    asWord += 1
                } else if follows {
                    asName += 1
                } else {
                    return
                }
            }
            count += 1
            spelled = spelled ?? word
        }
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
