import AwaazCore
import Foundation

/// Puts the person's dictionary words into a transcript from an engine that never saw them.
/// Parakeet Unified hears English with no bias, so a dictionary word comes out as the sounds it
/// is made of: "T3 code" for "T3 Code", "Etme" for "Aetme", "see vix" for "cvix". The matcher
/// looks at every run of one to three words joined by spaces or hyphens and writes the dictionary
/// word over it when the run spells the word apart from case, spaces and hyphens, or misses it by
/// a letter or two while sounding the same. Everything outside a replaced run is kept byte for
/// byte, punctuation and spacing included.
///
/// A wrong change is worse than a missed one. A near miss never replaces a run made only of common
/// English words or one with a number in it, never adds or drops a digit, never reaches a
/// dictionary word that is itself a common word, and needs four letters on both sides. A single
/// common word is never recased, and text that already is a dictionary word stays.
public struct DictionaryMatcher: Sendable {
    /// The most words one run of the text can span.
    static let longestRun = 3
    /// The fewest letters a run and a dictionary word need before a near miss counts.
    static let nearMissLetters = 4
    /// How far a near miss may be spelled from the dictionary word: letter edits per letter of
    /// the longer of the two, and at most this many edits. One edit in four or more letters.
    static let nearMissDistance = 0.25
    static let nearMissEdits = 2
    /// A single uncommon word that sounds like a single dictionary word once an accent's merged
    /// sounds are folded (`PhoneticKey.accentFolded`) may be spelled further off: "Avas" is three
    /// letters from "awaaz". Both must still be uncommon words, so the reach stays narrow.
    static let accentMissDistance = 0.6
    static let accentMissEdits = 3

    private let terms: [Term]
    /// Term indices by each way the term is spelled, lowercase, without spaces or hyphens.
    private let byForm: [String: [Int]]
    /// Term indices and forms by the sound of the form, for the near misses.
    private let bySound: [String: [(term: Int, form: String)]]
    /// Single uncommon words by their accent-folded sound, for the wider near misses.
    private let byFoldedSound: [String: [(term: Int, form: String)]]
    /// The dictionary words as written, which the text keeps wherever it already has them.
    private let written: Set<String>

    /// Creates a matcher for the dictionary `words`. A word without letters or digits is ignored.
    public init(words: [String]) {
        let terms = words.compactMap(Term.init)
        var byForm: [String: [Int]] = [:]
        var bySound: [String: [(term: Int, form: String)]] = [:]
        var byFoldedSound: [String: [(term: Int, form: String)]] = [:]
        for (index, term) in terms.enumerated() {
            for form in term.forms {
                byForm[form, default: []].append(index)
                // An ordinary English word's near misses are mostly ordinary English too, as
                // "chroma" is for Chrome: such a dictionary word is only recased or rejoined.
                guard !term.isCommon, form.count >= Self.nearMissLetters else { continue }
                bySound[PhoneticKey.of(form), default: []].append((index, form))
                if term.wordCount == 1 {
                    byFoldedSound[PhoneticKey.accentFolded(PhoneticKey.of(form)), default: []]
                        .append((index, form))
                }
            }
        }
        self.terms = terms
        self.byForm = byForm
        self.bySound = bySound
        self.byFoldedSound = byFoldedSound
        written = Set(terms.map(\.text))
    }

    /// Creates a matcher for a dictionary's `words` and the written side of its `replacements`:
    /// the Dictionary page keeps a word to know as a replacement, its two sides matching or its
    /// heard side a way the engine gets it wrong ("Evon" written as "ayvon"), so what a
    /// replacement writes is a word the person wants in their text.
    public init(words: [String], replacements: [Replacement]) {
        var seen = Set<String>()
        self.init(words: (words + replacements.map(\.written)).filter { seen.insert($0).inserted })
    }

    /// Whether the matcher suits a take in `locale`: its common words and its sense of how a
    /// word sounds are English, so it runs on English takes only.
    public static func applies(to locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    /// `text` with every run the dictionary corrects replaced, left to right.
    public func correct(_ text: String) -> String {
        guard !terms.isEmpty, !text.isEmpty else { return text }
        return corrected(text).text
    }

    /// `correct(_:)` as a pass over shaped text: each dictionary word it writes is one span over
    /// the words it replaced.
    public func correct(_ text: ShapedText) -> ShapedText {
        guard !terms.isEmpty, !text.text.isEmpty else { return text }
        return text.passed(through: corrected(text.text).pieces)
    }

    /// `correct(_:)`, with what each dictionary word was written over.
    private func corrected(_ text: String) -> ShapedPieces {
        let tokens = TextToken.tokenize(text[...])
        let words = tokens.indices.filter { tokens[$0].isWord }
        let protected = writtenRuns(words, in: tokens)
        // Words glued together by punctuation without a space, as in "flayt.md", "executor.sh"
        // or "a/b", are one word to the reader: no run starts or ends inside one.
        let glued = words.indices.dropLast().map { index in
            let separator = tokens[words[index] + 1].text
            return !Self.joins(separator) && !separator.contains(where: \.isWhitespace)
        }
        let compared = words.map { Word(tokens[$0].text) }
        var matches: [Match] = []
        for first in words.indices where first == 0 || !glued[first - 1] {
            var run = Run()
            for last in first..<min(first + Self.longestRun, words.count) {
                if last > first, !Self.joins(tokens[words[last] - 1].text) { break }
                run.append(compared[last])
                if last < glued.count, glued[last] { continue }
                let start = tokens[words[first]].text.startIndex
                let end = tokens[words[last]].text.endIndex
                let range = first...last
                // A run may hold a dictionary word as written only whole, as "Claude" in
                // "Claude code" for "Claude Code"; it never changes part of one.
                guard
                    !protected.contains(where: {
                        $0.overlaps(range) && !(range.count > $0.count && range.contains($0))
                    })
                else { continue }
                let before = text[..<start].last { !$0.isWhitespace }
                let startsSentence = before.map { ".!?\n".contains($0) } ?? true
                matches += self.matches(
                    for: run, source: text[start..<end], range: range,
                    startsSentence: startsSentence)
            }
        }
        return splice(chosen(matches), into: tokens, words: words)
    }

    // MARK: Matching

    /// The runs of words that already are a dictionary word as written, which stay as they are.
    private func writtenRuns(_ words: [Int], in tokens: [TextToken]) -> [ClosedRange<Int>] {
        var protected: [ClosedRange<Int>] = []
        for first in words.indices {
            var source = ""
            for last in first..<min(first + Self.longestRun, words.count) {
                if last > first { source += tokens[words[last] - 1].text }
                source += tokens[words[last]].text
                if written.contains(source) { protected.append(first...last) }
            }
        }
        return protected
    }

    /// Every dictionary word that may replace `run`, which is `source` in the text and spans the
    /// words in `range`.
    private func matches(
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool
    ) -> [Match] {
        guard !run.isAllNumbers else { return [] }
        var found: [Match] = []
        for index in byForm[run.joined] ?? [] {
            let term = terms[index]
            let replacement = term.text(replacing: source, startsSentence: startsSentence)
            guard replacement != source else { continue }
            // A word that is spelled the same is only recased or rejoined, which a dictionary
            // word of several words always may do. A single dictionary word may not make a common
            // word of its own, or recase a common word the text has.
            if term.wordCount == 1 {
                guard !term.isCommon, !(run.count == 1 && run.isAllCommon) else { continue }
            }
            // Its sounded-out form must not be ordinary English: "ex code" stays, for "Xcode".
            if run.joined != term.forms[0], run.isAllCommon { continue }
            found.append(Match(term: index, range: range, replacement: replacement, distance: 0))
        }
        guard !run.isAllCommon, !run.hasNumber, run.joined.count >= Self.nearMissLetters else {
            return found
        }
        for (index, form) in bySound[PhoneticKey.of(run.joined)] ?? [] {
            let term = terms[index]
            // The sound ignores digits, so a near miss must keep them: "Qorra3" is not "Qorra".
            guard run.count <= term.wordCount + 1,
                run.joined.filter(\.isNumber) == form.filter(\.isNumber)
            else { continue }
            let edits = Self.editDistance(run.joined, form)
            let distance = Double(edits) / Double(max(run.joined.count, form.count))
            guard edits > 0, edits <= Self.nearMissEdits, distance <= Self.nearMissDistance
            else { continue }
            found.append(
                Match(
                    term: index, range: range,
                    replacement: term.text(replacing: source, startsSentence: startsSentence),
                    distance: distance))
        }
        guard run.count == 1 else { return found }
        let folded = PhoneticKey.accentFolded(PhoneticKey.of(run.joined))
        for (index, form) in byFoldedSound[folded] ?? [] {
            let term = terms[index]
            guard run.joined.filter(\.isNumber) == form.filter(\.isNumber) else { continue }
            let edits = Self.editDistance(run.joined, form)
            let distance = Double(edits) / Double(max(run.joined.count, form.count))
            guard edits > 0, edits <= Self.accentMissEdits, distance <= Self.accentMissDistance
            else { continue }
            found.append(
                Match(
                    term: index, range: range,
                    replacement: term.text(replacing: source, startsSentence: startsSentence),
                    distance: distance))
        }
        return found
    }

    /// The matches to apply: closest first, then longest, then leftmost, never two over the
    /// same word. A run is dropped when a shorter run inside it matches the same dictionary word,
    /// so "a Etme" keeps its "a" and becomes "a Aetme", not "Aetme".
    private func chosen(_ matches: [Match]) -> [Match] {
        let tightest = matches.filter { match in
            !matches.contains {
                $0.term == match.term && $0.range.count < match.range.count
                    && match.range.contains($0.range)
            }
        }
        let ranked = tightest.sorted { lhs, rhs in
            if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
            if lhs.range.count != rhs.range.count { return lhs.range.count > rhs.range.count }
            return lhs.range.lowerBound < rhs.range.lowerBound
        }
        var chosen: [Match] = []
        for match in ranked where !chosen.contains(where: { $0.range.overlaps(match.range) }) {
            chosen.append(match)
        }
        return chosen.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The text with each match's words, and the separators between them, replaced.
    private func splice(
        _ matches: [Match], into tokens: [TextToken], words: [Int]
    ) -> ShapedPieces {
        var offsets = [0]
        for token in tokens {
            offsets.append(offsets[offsets.count - 1] + token.text.utf16.count)
        }
        var output = ShapedPieces()
        var index = 0
        var pending = matches[...]
        while index < tokens.count {
            if let match = pending.first, words[match.range.lowerBound] == index {
                let end = words[match.range.upperBound] + 1
                output.write(
                    match.replacement, over: offsets[index]..<offsets[end],
                    origin: .matcher(term: terms[match.term].text))
                index = end
                pending = pending.dropFirst()
                continue
            }
            output.copy(tokens[index].text, at: offsets[index])
            index += 1
        }
        return output
    }

    /// Whether the separator between two words lets them be read as one run: spaces, or a hyphen
    /// with or without spaces, on one line.
    private static func joins(_ separator: Substring) -> Bool {
        let trimmed = separator.filter { $0 != " " && $0 != "\t" }
        return trimmed.isEmpty || trimmed == "-"
    }

    /// The Levenshtein distance between `a` and `b`, in characters.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        var current = previous
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                current[j] = min(substitution, previous[j] + 1, current[j - 1] + 1)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    // MARK: Parts

    /// One word of the text, as the matcher compares it; worked out once per word, not once
    /// per run it is in.
    private struct Word {
        /// Lowercase, letters and digits only.
        let letters: String
        let isNumber: Bool
        let isCommon: Bool

        init(_ text: Substring) {
            let lowered = text.lowercased()
            letters = lowered.filter { $0.isLetter || $0.isNumber }
            isNumber = lowered.allSatisfy(\.isNumber)
            isCommon = CommonWords.contains(lowered)
        }
    }

    /// One run of the text's words.
    private struct Run {
        var count = 0
        /// The words run together without what separates them, letters and digits only.
        var joined = ""
        var isAllCommon = true
        var isAllNumbers = true
        var hasNumber = false

        mutating func append(_ word: Word) {
            count += 1
            joined += word.letters
            isAllCommon = isAllCommon && word.isCommon
            isAllNumbers = isAllNumbers && word.isNumber
            hasNumber = hasNumber || word.isNumber
        }
    }

    /// One way to replace the words in `range`.
    private struct Match {
        /// The dictionary word's index.
        let term: Int
        let range: ClosedRange<Int>
        let replacement: String
        /// The near miss's spelling distance; 0 for a run spelled like the dictionary word.
        let distance: Double
    }

    /// One dictionary word and the ways it may come out of the recognizer.
    private struct Term: Sendable {
        /// The word as the person wrote it.
        let text: String
        let wordCount: Int
        /// Lowercase, letters and digits only: the written form first, then how it sounds when
        /// its first letter is said by name, "seevix" for "cvix".
        let forms: [String]
        /// A single word that is itself a common English word, such as "Unified".
        let isCommon: Bool
        /// An all-lowercase word, which follows the capital of a run at the start of a sentence.
        let adaptsCase: Bool

        /// Nil when `word` has no letters or digits.
        init?(_ word: String) {
            let text = word.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = TextToken.tokenize(text[...]).filter(\.isWord)
            let written = words.map { $0.text.lowercased().filter { $0.isLetter || $0.isNumber } }
                .joined()
            guard !written.isEmpty else { return nil }
            self.text = text
            wordCount = words.count
            forms = [written] + Self.sounded(written)
            isCommon = words.count == 1 && CommonWords.contains(words[0].text.lowercased())
            adaptsCase = text == text.lowercased()
        }

        /// The text for `source`, following its capitalization when the term adapts case: all
        /// caps stays all caps and a capital first letter capitalizes the term.
        /// The word as it replaces `source`. An all-lowercase word, as "awaaz" or "cvix", follows
        /// a run in capitals, and takes a capital first letter only at the start of a sentence:
        /// the engine capitalises a word it took for a name ("Avas"), which the person writes in
        /// lowercase.
        func text(replacing source: Substring, startsSentence: Bool = true) -> String {
            guard adaptsCase, source.first?.isUppercase == true else { return text }
            let letters = source.filter(\.isLetter)
            if letters.count > 1, letters.allSatisfy(\.isUppercase) { return text.uppercased() }
            guard startsSentence else { return text }
            return text.prefix(1).uppercased() + text.dropFirst()
        }

        /// The forms of a word whose first two letters cannot start an English syllable, as "cm"
        /// in "cvix" cannot: said with the first letter by name. Empty for any other word, and
        /// for one with no vowel after its first letter, an acronym like "MCP".
        private static func sounded(_ written: String) -> [String] {
            let letters = Array(written)
            guard letters.count >= 3, let names = letterNames[letters[0]],
                !"aeiouy".contains(letters[1]), letters[1] != "h",
                !onsets.contains(String(letters[0...1])),
                letters.dropFirst().contains(where: { "aeiouy".contains($0) })
            else { return [] }
            return names.map { $0 + written.dropFirst() }
        }

        /// The two-consonant starts English words have.
        private static let onsets: Set<String> = [
            "bl", "br", "cl", "cr", "dr", "dw", "fl", "fr", "gl", "gn", "gr", "kl", "kn", "kr",
            "pl", "pr", "ps", "qu", "sc", "sk", "sl", "sm", "sn", "sp", "sq", "st", "sw", "tr",
            "ts", "tw", "wr",
        ]

        /// How each consonant is said on its own, as a recognizer writes it.
        private static let letterNames: [Character: [String]] = [
            "b": ["be", "bee"], "c": ["see", "sea", "cee"], "d": ["dee"], "f": ["ef", "eff"],
            "g": ["gee"], "j": ["jay"], "k": ["kay"], "l": ["el"], "m": ["em"], "n": ["en"],
            "p": ["pee"], "q": ["cue"], "r": ["ar"], "s": ["es"], "t": ["tee", "tea"],
            "v": ["vee"], "x": ["ex"], "z": ["zee", "zed"],
        ]
    }
}

extension ClosedRange {
    /// Whether `other` lies wholly inside this range.
    fileprivate func contains(_ other: ClosedRange) -> Bool {
        lowerBound <= other.lowerBound && other.upperBound <= upperBound
    }
}
