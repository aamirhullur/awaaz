import Foundation

/// The words a take may write that it found on screen: the names and uncommon words in the front
/// window when the take started, for that take only. The right spelling of a misheard name is
/// usually already on screen ("Claude" in the chat the take answers), and the engine has no
/// dictionary of its own (vocabulary boosting was dropped on 2026-10-22: it swapped far more words
/// wrongly than it fixed). Nothing here is stored; it lives as long as the take.
///
/// A word counts when it is not common English ("Dresk", "mobbin"), or when the screen writes a
/// common word as a name far more often than as an ordinary word: "Claude" capitalised inside a
/// sentence, with a lowercase "claude" at most now and then. Only a capital right after a
/// lowercase word says so ("I asked Claude"), and twice: one at the start of a line or a sentence, or in a run of capitals,
/// says nothing, so labels and titles ("Settings", "New Thread", "Claude Code") never make one
/// count, and a label read beside another ("3 unread Done") rarely does twice.
/// A word in capitals is a heading or an acronym, never kept.
public struct ScreenWords: Sendable, Equatable {
    /// The most words kept, the most frequent first: a long chat holds thousands, and the
    /// matcher's reach grows with every one.
    public static let mostWords = 300
    /// The fewest letters a word needs: shorter ones sound like too many others.
    static let fewestLetters = 4
    /// How often a common word must stand as a name before it counts as one.
    static let nameUses = 2

    /// The words a take may write, as the screen spells them, the most frequent first.
    public let names: [String]
    /// How often each word is on screen, lowercase. A heard word the screen shows about as often
    /// as the word that would replace it was likely meant.
    let seen: [String: Int]

    /// No words, as for a take whose screen could not be read.
    public init() {
        names = []
        seen = [:]
    }

    /// The words worth keeping from `text`, the front window's text with a line break between
    /// separate pieces of it.
    public init(text: String) {
        var seen: [String: Int] = [:]
        var counts: [String: Int] = [:]
        /// How each word is spelled on screen, the first spelling kept.
        var spelled: [String: String] = [:]
        /// How each word is spelled where it stands as a name, inside a sentence with a capital.
        var named: [String: String] = [:]
        var asName: [String: Int] = [:]
        var asWord: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            // Whether the word before, in the same sentence, is in lowercase.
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
        self.seen = seen
    }

    /// Whether the screen gave nothing to write.
    public var isEmpty: Bool { names.isEmpty }

    /// Whether a common word stands as a name: written as one at least twice, and far more often
    /// than as an ordinary word. A chat thread writes names in lowercase now and then ("corrected
    /// cloud to claude", 2026-11-03, kept Claude off the list), while a word that is both ("ask
    /// Mark, then mark it done") is written both ways about as often.
    static func standsAsName(asName: Int, asWord: Int) -> Bool {
        asName >= nameUses && asName >= 3 * asWord
    }

    /// Whether `word`, lowercase, is a common word with an ending the list lacks, as "merges",
    /// "rebuilds" or "verdicts" are: ordinary English, however rare the form.
    static func isInflected(_ word: String) -> Bool {
        ["s", "es", "ed", "ing", "er", "ly"].contains { ending in
            word.hasSuffix(ending) && word.count - ending.count >= 3
                && CommonWords.contains(String(word.dropLast(ending.count)))
        }
    }

    /// `word` without a possessive "'s", so "Claude's" counts as "Claude".
    private static func withoutPossessive(_ word: Substring) -> Substring {
        guard word.count > 3, word.lowercased().hasSuffix("'s") else { return word }
        return word.dropLast(2)
    }
}
