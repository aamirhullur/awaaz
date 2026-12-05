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

    /// No words, as for a take whose screen could not be read.
    public init() {
        names = []
        known = []
        seen = [:]
    }

    /// The words worth keeping from `text`, the front window's text with a line break between separate pieces of it.
    public init(text: String) {
        var seen: [String: Int] = [:]
        var counts: [String: Int] = [:]
        var spelled: [String: String] = [:]
        // ADR 0008 D72
        var named: [String: String] = [:]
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
                if follows, word.first?.isUppercase == true, named[lowered] == nil {
                    named[lowered] = String(word)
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
        names = kept.sorted { (counts[$0]!, $1) > (counts[$1]!, $0) }
            .prefix(Self.mostWords).compactMap { named[$0] ?? spelled[$0] }
        known = []
        self.seen = seen
    }

    // ADR 0017 D25
    /// `screen`'s words with the names given outright, such as a call's attendees: each word of them is known, and one that is not common English is also kept wherever it stands, ahead of the screen's.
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
        let given = known.filter { !CommonWords.contains($0.lowercased()) }
        let added = Set(given.map { $0.lowercased() })
        var seen = screen.seen
        for word in added { seen[word, default: 0] += 1 }
        self.names = given + screen.names.filter { !added.contains($0.lowercased()) }
        self.known = known
        self.seen = seen
    }

    /// Whether the screen gave nothing to write.
    public var isEmpty: Bool { names.isEmpty }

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
