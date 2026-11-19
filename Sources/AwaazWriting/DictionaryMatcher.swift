import AwaazCore
import Foundation

/// Puts the person's dictionary words into a transcript from an engine that never saw them.
/// Parakeet Unified hears English with no bias, so a dictionary word comes out as the sounds it
/// is made of: "T3 code" for "T3 Code", "Edne" for "Aedne", "see mux" for "cmux". The matcher
/// looks at every run of one to three words joined by spaces or hyphens and writes the dictionary
/// word over it when the run spells the word apart from case, spaces and hyphens, or misses it by
/// a letter or two while sounding the same. Everything outside a replaced run is kept byte for
/// byte, punctuation and spacing included.
///
/// A wrong change is worse than a missed one. A near miss never replaces a run made only of common
/// English words or one with a number in it, never adds or drops a digit, never reaches a
/// dictionary word that is itself a common word, and needs four letters on both sides. A single
/// common word is never recased, and text that already is a dictionary word stays. A run's last
/// word is matched without a possessive "'s", which the dictionary word then keeps: "Edne's"
/// becomes "Aedne's". A contraction ("don't", "what's") never becomes a word on screen.
///
/// A word glued together by punctuation, as "claude.md" is, is matched only whole and only
/// against a dictionary word glued by the same punctuation. It becomes that word when at least
/// one part is spelled the same and every other part sounds the same, with as many beats and
/// the same first letter: "cloud.md", "clot.md" and "clod.md" become "claude.md", and
/// "crowd.md", "see/mux" and "building.md" stay. The punctuation and the part spelled the same
/// are the evidence a common word alone ("cloud") is not.
///
/// Words found on screen when the take started (`ScreenWords`) count for that take only, and
/// only as single words, apart from rejoining a split one ("open usage" for "openusage"). They,
/// and the dictionary words on screen, may replace a single heard word that sounds the same, even
/// a common one ("cloud" for "Claude" while the chat shows Claude), unless the screen shows the
/// heard word about as often, which then was likely meant: at least half as often as the word
/// that would replace it. Less is most likely the same mishearing pasted before, in the thread the
/// take answers. Measured on 2,314 real takes against a real
/// window (2026-11-03): looser rules turned "worked" into "workday" and "dots" into "TODOs", so a
/// common word becomes only a dictionary word or a capitalised name with its first letter, and
/// where a screen word and the dictionary both match, the dictionary wins.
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
    /// How many of `terms` are the dictionary's; the rest came from the screen.
    private let dictionaryCount: Int
    /// The single-word terms on screen by sound, accent-folded sound and loose sound
    /// (`looseSound`), for the reach only they have.
    private let screenBySound: [String: [(term: Int, form: String)]]
    /// How often each word is on screen, lowercase.
    private let screenSeen: [String: Int]
    /// The words this matcher took from the screen, as it writes them: a span the matcher wrote
    /// with one of these came from the screen, not the dictionary.
    public let screenTerms: Set<String>
    /// Term indices by each way the term is spelled, lowercase, without spaces or hyphens.
    private let byForm: [String: [Int]]
    /// Term indices and forms by the sound of the form, for the near misses.
    private let bySound: [String: [(term: Int, form: String)]]
    /// Single uncommon words by their accent-folded sound, for the wider near misses.
    private let byFoldedSound: [String: [(term: Int, form: String)]]
    /// The dictionary words as written, which the text keeps wherever it already has them.
    private let written: Set<String>
    /// The dictionary's words glued together by punctuation, as "claude.md" is.
    private let gluedTerms: [Int]

    /// Creates a matcher for the dictionary `words`. A word without letters or digits is ignored.
    public init(words: [String]) {
        self.init(words: words, screen: ScreenWords())
    }

    /// Creates a matcher for the dictionary `words` and the words on screen. A screen word the
    /// dictionary already has, in any case, is the dictionary's.
    public init(words: [String], screen: ScreenWords) {
        let dictionary = words.compactMap(Term.init)
        var known: [String: Int] = [:]
        for (index, term) in dictionary.enumerated() where term.wordCount == 1 {
            known[term.forms[0]] = known[term.forms[0]] ?? index
        }
        let fromScreen = screen.names.filter { known[Self.letters(of: $0)] == nil }
            .compactMap(Term.init)
        let terms = dictionary + fromScreen
        let onScreen = screen.names.compactMap { known[Self.letters(of: $0)] }
        var byForm: [String: [Int]] = [:]
        var bySound: [String: [(term: Int, form: String)]] = [:]
        var byFoldedSound: [String: [(term: Int, form: String)]] = [:]
        for (index, term) in terms.enumerated() {
            for form in term.forms {
                byForm[form, default: []].append(index)
                // A screen word reaches a heard word only through `screenMatches`.
                guard index < dictionary.count else { continue }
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
        var screenBySound: [String: [(term: Int, form: String)]] = [:]
        for index in onScreen + Array(dictionary.count..<terms.count) {
            let form = terms[index].forms[0]
            guard terms[index].wordCount == 1, form.count >= Self.nearMissLetters else { continue }
            let sound = PhoneticKey.of(form)
            for key in Set([sound, PhoneticKey.accentFolded(sound), Self.looseSound(sound)]) {
                screenBySound[key, default: []].append((index, form))
            }
        }
        self.terms = terms
        dictionaryCount = dictionary.count
        self.screenBySound = screenBySound
        screenSeen = screen.seen
        screenTerms = Set(fromScreen.map(\.text))
        self.byForm = byForm
        self.bySound = bySound
        self.byFoldedSound = byFoldedSound
        written = Set(terms.map(\.text))
        gluedTerms = dictionary.indices.filter { dictionary[$0].glued != nil }
    }

    /// Creates a matcher for a dictionary's `words` and the written side of its `replacements`:
    /// the Dictionary page keeps a word to know as a replacement, its two sides matching or its
    /// heard side a way the engine gets it wrong ("Evon" written as "ayvon"), so what a
    /// replacement writes is a word the person wants in their text.
    public init(words: [String], replacements: [Replacement], screen: ScreenWords = ScreenWords()) {
        var seen = Set<String>()
        self.init(
            words: (words + replacements.map(\.written)).filter { seen.insert($0).inserted },
            screen: screen)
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
        // Words glued together by punctuation without a space, as in "claude.md", "executor.sh"
        // or "a/b", are one word to the reader: no run starts or ends inside one.
        let glued = words.indices.dropLast().map { Self.glues(tokens[words[$0] + 1].text) }
        let compared = words.map { Word(tokens[$0].text) }
        var matches: [Match] = []
        for first in words.indices where first == 0 || !glued[first - 1] {
            var run = Run()
            for last in first..<min(first + Self.longestRun, words.count) {
                if last > first,
                    !Self.joins(tokens[words[last] - 1].text) || compared[last - 1].isPossessive
                {
                    break
                }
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
                let source = text[start..<end]
                let ending = run.isPossessive ? source.suffix(2) : ""
                matches += self.matches(
                    for: run, source: source.dropLast(ending.count), range: range,
                    startsSentence: Self.startsSentence(at: start, in: text),
                    followsName: Self.followsName(first, words: words, tokens: tokens)
                ).map {
                    Match(
                        term: $0.term, range: $0.range, replacement: $0.replacement + ending,
                        distance: $0.distance)
                }
            }
        }
        var first = 0
        for last in words.indices where last == glued.count || !glued[last] {
            if last > first {
                // A glued word the dictionary has as written stays, even where another glued
                // dictionary word sounds like it: "cloud.md" and "claude.md" never swap.
                if !protected.contains(first...last) {
                    matches += gluedMatches(
                        first...last, compared, words: words, tokens: tokens, in: text)
                }
            }
            first = last + 1
        }
        return splice(chosen(matches), into: tokens, words: words)
    }

    /// Whether the text at `start` begins a sentence. A line break is whitespace too, so it is
    /// looked for before the rest is skipped.
    private static func startsSentence(at start: String.Index, in text: String) -> Bool {
        let before = text[..<start].last { $0.isNewline || !$0.isWhitespace }
        return before.map { $0.isNewline || ".!?".contains($0) } ?? true
    }

    /// The glued dictionary words that may replace the words in `range`, glued together.
    private func gluedMatches(
        _ range: ClosedRange<Int>, _ compared: [Word], words: [Int], tokens: [TextToken],
        in text: String
    ) -> [Match] {
        let parts = range.map { compared[$0].letters }
        let separators = range.dropLast().map { String(tokens[words[$0] + 1].text) }
        let whole = text[
            tokens[words[range.lowerBound]].text
                .startIndex..<tokens[words[range.upperBound]].text.endIndex]
        let ending = compared[range.upperBound].isPossessive ? whole.suffix(2) : ""
        let source = whole.dropLast(ending.count)
        var found: [Match] = []
        for index in gluedTerms {
            let term = terms[index]
            guard let glued = term.glued, glued.separators == separators,
                glued.parts != parts, zip(glued.parts, parts).contains(where: { $0.0 == $0.1 }),
                zip(glued.parts, parts).allSatisfy({ $0.0 == $0.1 || Self.soundsLike($0.1, $0.0) })
            else { continue }
            let replacement = term.text(
                replacing: source,
                startsSentence: Self.startsSentence(at: source.startIndex, in: text))
            guard replacement != source else { continue }
            let heard = parts.joined()
            let distance =
                Double(Self.editDistance(heard, term.forms[0]))
                / Double(max(heard.count, term.forms[0].count))
            found.append(
                Match(
                    term: index, range: range, replacement: replacement + ending, distance: distance
                ))
        }
        return found
    }

    /// Whether the heard part of a glued word may stand for the dictionary's: letters only, the
    /// same sound, beats and first letter. "clot" (KLT) is "claude" (KLT); "crowd" (KRT) is not.
    private static func soundsLike(_ heard: String, _ part: String) -> Bool {
        heard.count >= 3 && heard.allSatisfy(\.isLetter) && part.allSatisfy(\.isLetter)
            && heard.first == part.first && PhoneticKey.of(heard) == PhoneticKey.of(part)
            && syllables(heard) == syllables(part)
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
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool,
        followsName: Bool
    ) -> [Match] {
        guard !run.isAllNumbers else { return [] }
        var found: [Match] = []
        // A digit is also read as the word it says, so "5tran" and "5 tran" are spelled like
        // fivetran: an exact spelling only, never a near miss.
        var spelled = byForm[run.joined] ?? []
        if run.spoken != run.joined {
            spelled += (byForm[run.spoken] ?? []).filter { !spelled.contains($0) }
        }
        for index in spelled {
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
            // A screen word only rejoins here; a single word is `screenMatches`'s.
            if index >= dictionaryCount, run.count == 1 { continue }
            found.append(Match(term: index, range: range, replacement: replacement, distance: 0))
        }
        guard !run.isAllCommon, !run.hasNumber, run.joined.count >= Self.nearMissLetters else {
            return found
                + screenMatches(
                    for: run, source: source, range: range, startsSentence: startsSentence,
                    followsName: followsName)
        }
        for (index, form) in bySound[PhoneticKey.of(run.joined)] ?? [] {
            let term = terms[index]
            // The sound ignores digits, so a near miss must keep them: "Qwen3" is not "Qwen".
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
        found += screenMatches(
            for: run, source: source, range: range, startsSentence: startsSentence,
            followsName: followsName)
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

    /// The words on screen that may replace a single heard word, a few letters apart at most,
    /// when the word neither gains nor loses an ending ("repo" is not "repos"). An uncommon heard
    /// word may become one with the same or a loose sound, as "clawed" (KLWT) does "Claude" (KLT),
    /// starting with the same letter, or both with a vowel, when the screen shows the heard word
    /// less than half as often. A common one needs the same sound, and becomes only a dictionary word
    /// or a capitalised name with its first letter: "cloud" becomes "Claude", "worked" never
    /// becomes "workday". Recasing is for names: "grok" becomes "Grok", "done" never "Done".
    /// A common word right after another name stays: "Google's Cloud" and "Railway Cloud" name
    /// a cloud. Each match ranks behind any dictionary match over the same words.
    private func screenMatches(
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool,
        followsName: Bool
    ) -> [Match] {
        // A heard apostrophe left in `source` is a contraction the engine heard, which the screen
        // word would drop: "Let's" became "Leads" with a Leads page on screen (2026-11-04), and
        // "don't" "Dundee" with Dundee in the chat.
        guard !screenBySound.isEmpty, run.count == 1, !run.hasNumber,
            run.joined.count >= Self.nearMissLetters, run.joined.allSatisfy(\.isLetter),
            !source.contains("'")
        else { return [] }
        let sound = PhoneticKey.of(run.joined)
        let keys = Set([sound, PhoneticKey.accentFolded(sound), Self.looseSound(sound)])
        var found: [Match] = []
        for (index, form) in keys.flatMap({ screenBySound[$0] ?? [] }) {
            let term = terms[index]
            let fromDictionary = index < dictionaryCount
            // Capitalised and nothing more: "TODOs" is no name for "today's".
            let isName =
                term.text.first?.isUppercase == true
                && term.text.dropFirst().allSatisfy { !$0.isLetter || $0.isLowercase }
            let sameSound =
                PhoneticKey.of(form) == sound
                || PhoneticKey.accentFolded(PhoneticKey.of(form)) == PhoneticKey.accentFolded(sound)
            // The sound key drops vowels, so "sent", "sound" and "signed" are all "Sonnet" (SNT):
            // the beats must match too.
            guard Self.syllables(form) == Self.syllables(run.joined) else { continue }
            let sameStart =
                form.first == run.joined.first
                || (form.first.map { "aeiou".contains($0) } == true
                    && run.joined.first.map { "aeiou".contains($0) } == true)
            if form == run.joined {
                guard isName, !run.isAllCommon else { continue }
            } else {
                guard !form.hasPrefix(run.joined), !run.joined.hasPrefix(form), sameStart else {
                    continue
                }
                if run.isAllCommon {
                    // How often the screen shows the heard word says nothing here: a thread about
                    // Claude quotes "cloud" as often as it names Claude (2026-11-03, where it kept
                    // every "cloud code"), while the speaker meant Claude about 9 times in 10.
                    guard sameSound, !followsName,
                        fromDictionary || (isName && form.first == run.joined.first)
                    else { continue }
                } else {
                    guard screenSeen[run.joined, default: 0] * 2 < screenSeen[form, default: 0]
                    else { continue }
                }
            }
            let edits = Self.editDistance(run.joined, form)
            let distance = Double(edits) / Double(max(run.joined.count, form.count))
            guard edits <= Self.accentMissEdits, distance <= Self.accentMissDistance else {
                continue
            }
            let replacement = term.text(replacing: source, startsSentence: startsSentence)
            guard replacement != source, !found.contains(where: { $0.term == index }) else {
                continue
            }
            found.append(
                Match(term: index, range: range, replacement: replacement, distance: 1 + distance))
        }
        return found
    }

    /// Whether the word at `index` in `words` comes right after a name in the same sentence: a
    /// possessive ("Google's"), or a capitalised word that does not start the sentence ("use
    /// Google Cloud"), other than "I".
    static func followsName(_ index: Int, words: [Int], tokens: [TextToken]) -> Bool {
        guard index > 0 else { return false }
        let between = { (word: Int) in tokens[words[word] - 1].text }
        guard between(index).allSatisfy(\.isWhitespace) else { return false }
        let previous = tokens[words[index - 1]].text
        if previous.lowercased().hasSuffix("'s") || previous.hasSuffix("s'") { return true }
        guard previous.first?.isUppercase == true, previous != "I", index > 1 else { return false }
        return !between(index - 1).contains(where: { ".!?\n".contains($0) })
    }

    /// About how many syllables `word`, lowercase letters, has: its runs of vowels, less a
    /// silent final "e" ("Claude" has one) and an "ed" or "es" that adds no beat ("signed" has
    /// one).
    static func syllables(_ word: String) -> Int {
        let letters = Array(word)
        var count = 0
        var inVowel = false
        for letter in letters {
            let vowel = "aeiouy".contains(letter)
            if vowel, !inVowel { count += 1 }
            inVowel = vowel
        }
        guard count > 1, letters.count > 3 else { return max(count, 1) }
        let before = letters[letters.count - 3]
        if word.hasSuffix("e"), !word.hasSuffix("le"),
            !"aeiouy".contains(letters[letters.count - 2])
        {
            count -= 1
        } else if word.hasSuffix("ed"), !"td".contains(before) {
            count -= 1
        } else if word.hasSuffix("es"), !"sxzhc".contains(before) {
            count -= 1
        }
        return max(count, 1)
    }

    /// A sound with its w, h and y sounds left out, which an accent adds or drops: "clawed"
    /// (KLWT) and "Claude" (KLT) are both KLT.
    private static func looseSound(_ key: String) -> String {
        key.filter { !"WHY".contains($0) }
    }

    /// The matches to apply: closest first, then longest, then leftmost, never two over the
    /// same word. A run is dropped when a shorter run inside it matches the same dictionary word,
    /// so "a Edne" keeps its "a" and becomes "a Aedne", not "Aedne".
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

    /// `word` lowercase, letters and digits only, as a term's first form is.
    private static func letters(of word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Whether the separator between two words lets them be read as one run: spaces, or a hyphen
    /// with or without spaces, on one line.
    private static func joins(_ separator: Substring) -> Bool {
        let trimmed = separator.filter { $0 != " " && $0 != "\t" }
        return trimmed.isEmpty || trimmed == "-"
    }

    /// Whether the separator between two words makes them one word to the reader, as the "." in
    /// "claude.md" does: punctuation other than a hyphen, with no space.
    private static func glues(_ separator: Substring) -> Bool {
        !joins(separator) && !separator.contains(where: \.isWhitespace)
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
        /// Lowercase, letters and digits only, without a possessive "'s".
        let letters: String
        /// `letters` with each run of digits written as the number it says: "fivetran" for
        /// "5tran".
        let spoken: String
        let isNumber: Bool
        let isCommon: Bool
        /// Ends in "'s", which the engine writes on the word it belongs to, and is no common
        /// word: a common one is a contraction, as "what's" and "where's" are, or a word's
        /// possessive the dictionary has no use for.
        let isPossessive: Bool

        init(_ text: Substring) {
            let whole = text.lowercased()
            isPossessive = text.count > 3 && whole.hasSuffix("'s") && !CommonWords.contains(whole)
            let lowered = isPossessive ? String(whole.dropLast(2)) : whole
            letters = lowered.filter { $0.isLetter || $0.isNumber }
            spoken = Self.spoken(letters)
            isNumber = lowered.allSatisfy(\.isNumber)
            isCommon = CommonWords.contains(lowered)
        }

        /// `letters` with each run of ASCII digits spelled out in English, letters only.
        private static func spoken(_ letters: String) -> String {
            guard letters.contains(where: { $0.isASCII && $0.isWholeNumber }) else {
                return letters
            }
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.numberStyle = .spellOut
            var result = ""
            var digits = ""
            func flush() {
                guard !digits.isEmpty else { return }
                let said = Int(digits).flatMap { formatter.string(from: NSNumber(value: $0)) }
                result += said.map { $0.filter(\.isLetter) } ?? digits
                digits = ""
            }
            for character in letters {
                if character.isASCII, character.isWholeNumber {
                    digits.append(character)
                } else {
                    flush()
                    result.append(character)
                }
            }
            flush()
            return result
        }
    }

    /// One run of the text's words.
    private struct Run {
        var count = 0
        /// The words run together without what separates them, letters and digits only.
        var joined = ""
        /// `joined` with its digits written as words.
        var spoken = ""
        var isAllCommon = true
        var isAllNumbers = true
        var hasNumber = false
        /// The last word ends in "'s", which `joined` leaves out.
        var isPossessive = false

        mutating func append(_ word: Word) {
            count += 1
            isPossessive = word.isPossessive
            joined += word.letters
            spoken += word.spoken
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
        /// its first letter is said by name, "seemux" for "cmux".
        let forms: [String]
        /// A single word that is itself a common English word, such as "Unified".
        let isCommon: Bool
        /// An all-lowercase word, which follows the capital of a run at the start of a sentence.
        let adaptsCase: Bool
        /// For a word glued together by punctuation without spaces, as "claude.md" is: its parts,
        /// lowercase letters and digits, and what is between them. Nil for any other word.
        let glued: (parts: [String], separators: [String])?

        /// Nil when `word` has no letters or digits.
        init?(_ word: String) {
            let text = word.trimmingCharacters(in: .whitespacesAndNewlines)
            let tokens = TextToken.tokenize(text[...])
            let words = tokens.filter(\.isWord)
            let parts = words.map { $0.text.lowercased().filter { $0.isLetter || $0.isNumber } }
            let written = parts.joined()
            guard !written.isEmpty else { return nil }
            let separators = tokens.filter { !$0.isWord }.map { String($0.text) }
            glued =
                words.count > 1 && tokens.first?.isWord == true && tokens.last?.isWord == true
                    && separators.allSatisfy({
                        DictionaryMatcher.glues($0[...])
                    })
                ? (parts, separators) : nil
            self.text = text
            wordCount = words.count
            forms = [written] + Self.sounded(written)
            isCommon = words.count == 1 && CommonWords.contains(words[0].text.lowercased())
            adaptsCase = text == text.lowercased()
        }

        /// The text for `source`, following its capitalization when the term adapts case: all
        /// caps stays all caps and a capital first letter capitalizes the term.
        /// The word as it replaces `source`. An all-lowercase word, as "awaaz" or "cmux", follows
        /// a run in capitals, and takes a capital first letter only at the start of a sentence:
        /// the engine capitalises a word it took for a name ("Avas"), which the person writes in
        /// lowercase.
        func text(replacing source: Substring, startsSentence: Bool = true) -> String {
            // A run that opens with a digit has no capital to follow, so the sentence decides.
            let opensWithDigit = source.first?.isNumber == true && startsSentence
            guard adaptsCase, source.first?.isUppercase == true || opensWithDigit else {
                return text
            }
            let letters = source.filter(\.isLetter)
            if letters.count > 1, letters.allSatisfy(\.isUppercase) { return text.uppercased() }
            guard startsSentence else { return text }
            return text.prefix(1).uppercased() + text.dropFirst()
        }

        /// The forms of a word whose first two letters cannot start an English syllable, as "cm"
        /// in "cmux" cannot: said with the first letter by name. Empty for any other word, and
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
