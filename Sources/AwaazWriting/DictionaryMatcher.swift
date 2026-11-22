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
    static let longestRun = 3
    // ADR 0008 D19
    static let nearMissLetters = 4
    // ADR 0008 D20
    static let nearMissDistance = 0.25
    static let nearMissEdits = 2
    // ADR 0008 D21
    static let accentMissDistance = 0.6
    static let accentMissEdits = 3

    private let terms: [Term]
    // ADR 0008 D22
    private let dictionaryCount: Int
    // ADR 0008 D23
    private let screenBySound: [String: [(term: Int, form: String)]]
    private let screenSeen: [String: Int]
    /// The words this matcher took from the screen, as it writes them: a span the matcher wrote
    /// with one of these came from the screen, not the dictionary.
    public let screenTerms: Set<String>
    // ADR 0008 D24
    private let byForm: [String: [Int]]
    private let bySound: [String: [(term: Int, form: String)]]
    // ADR 0008 D25
    private let byFoldedSound: [String: [(term: Int, form: String)]]
    // ADR 0008 D26
    private let written: Set<String>
    // ADR 0008 D27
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
                // ADR 0008 D28
                guard index < dictionary.count else { continue }
                // ADR 0008 D29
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

    private func corrected(_ text: String) -> ShapedPieces {
        let tokens = TextToken.tokenize(text[...])
        let words = tokens.indices.filter { tokens[$0].isWord }
        let protected = writtenRuns(words, in: tokens)
        // ADR 0008 D30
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
                // ADR 0008 D31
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
                // ADR 0008 D32
                if !protected.contains(first...last) {
                    matches += gluedMatches(
                        first...last, compared, words: words, tokens: tokens, in: text)
                }
            }
            first = last + 1
        }
        return splice(chosen(matches), into: tokens, words: words)
    }

    // ADR 0008 D33
    private static func startsSentence(at start: String.Index, in text: String) -> Bool {
        let before = text[..<start].last { $0.isNewline || !$0.isWhitespace }
        return before.map { $0.isNewline || ".!?".contains($0) } ?? true
    }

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

    // ADR 0008 D34
    private static func soundsLike(_ heard: String, _ part: String) -> Bool {
        heard.count >= 3 && heard.allSatisfy(\.isLetter) && part.allSatisfy(\.isLetter)
            && heard.first == part.first && PhoneticKey.of(heard) == PhoneticKey.of(part)
            && syllables(heard) == syllables(part)
    }

    // ADR 0008 D35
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

    private func matches(
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool,
        followsName: Bool
    ) -> [Match] {
        guard !run.isAllNumbers else { return [] }
        var found: [Match] = []
        // ADR 0008 D36
        var spelled = byForm[run.joined] ?? []
        if run.spoken != run.joined {
            spelled += (byForm[run.spoken] ?? []).filter { !spelled.contains($0) }
        }
        for index in spelled {
            let term = terms[index]
            let replacement = term.text(replacing: source, startsSentence: startsSentence)
            guard replacement != source else { continue }
            // ADR 0008 D37
            if term.wordCount == 1 {
                guard !term.isCommon, !(run.count == 1 && run.isAllCommon) else { continue }
            }
            // ADR 0008 D38
            if run.joined != term.forms[0], run.isAllCommon { continue }
            // ADR 0008 D39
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
            // ADR 0008 D40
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

    // ADR 0008 D41
    private func screenMatches(
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool,
        followsName: Bool
    ) -> [Match] {
        // ADR 0008 D42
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
            // ADR 0008 D43
            let isName =
                term.text.first?.isUppercase == true
                && term.text.dropFirst().allSatisfy { !$0.isLetter || $0.isLowercase }
            let sameSound =
                PhoneticKey.of(form) == sound
                || PhoneticKey.accentFolded(PhoneticKey.of(form)) == PhoneticKey.accentFolded(sound)
            // ADR 0008 D44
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
                    // ADR 0008 D45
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

    // ADR 0008 D46
    static func followsName(_ index: Int, words: [Int], tokens: [TextToken]) -> Bool {
        guard index > 0 else { return false }
        let between = { (word: Int) in tokens[words[word] - 1].text }
        guard between(index).allSatisfy(\.isWhitespace) else { return false }
        let previous = tokens[words[index - 1]].text
        if previous.lowercased().hasSuffix("'s") || previous.hasSuffix("s'") { return true }
        guard previous.first?.isUppercase == true, previous != "I", index > 1 else { return false }
        return !between(index - 1).contains(where: { ".!?\n".contains($0) })
    }

    // ADR 0008 D47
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

    // ADR 0008 D48
    private static func looseSound(_ key: String) -> String {
        key.filter { !"WHY".contains($0) }
    }

    // ADR 0008 D49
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

    private static func letters(of word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    // ADR 0008 D50
    private static func joins(_ separator: Substring) -> Bool {
        let trimmed = separator.filter { $0 != " " && $0 != "\t" }
        return trimmed.isEmpty || trimmed == "-"
    }

    // ADR 0008 D51
    private static func glues(_ separator: Substring) -> Bool {
        !joins(separator) && !separator.contains(where: \.isWhitespace)
    }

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

    // ADR 0008 D52
    private struct Word {
        // ADR 0008 D53
        let letters: String
        // ADR 0008 D54
        let spoken: String
        let isNumber: Bool
        let isCommon: Bool
        // ADR 0008 D55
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

    private struct Run {
        var count = 0
        var joined = ""
        var spoken = ""
        var isAllCommon = true
        var isAllNumbers = true
        var hasNumber = false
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

    private struct Match {
        let term: Int
        let range: ClosedRange<Int>
        let replacement: String
        let distance: Double
    }

    private struct Term: Sendable {
        let text: String
        let wordCount: Int
        // ADR 0008 D56
        let forms: [String]
        let isCommon: Bool
        // ADR 0008 D57
        let adaptsCase: Bool
        // ADR 0008 D58
        let glued: (parts: [String], separators: [String])?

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

        // ADR 0008 D59
        func text(replacing source: Substring, startsSentence: Bool = true) -> String {
            // ADR 0008 D60
            let opensWithDigit = source.first?.isNumber == true && startsSentence
            guard adaptsCase, source.first?.isUppercase == true || opensWithDigit else {
                return text
            }
            let letters = source.filter(\.isLetter)
            if letters.count > 1, letters.allSatisfy(\.isUppercase) { return text.uppercased() }
            guard startsSentence else { return text }
            return text.prefix(1).uppercased() + text.dropFirst()
        }

        // ADR 0008 D61
        private static func sounded(_ written: String) -> [String] {
            let letters = Array(written)
            guard letters.count >= 3, let names = letterNames[letters[0]],
                !"aeiouy".contains(letters[1]), letters[1] != "h",
                !onsets.contains(String(letters[0...1])),
                letters.dropFirst().contains(where: { "aeiouy".contains($0) })
            else { return [] }
            return names.map { $0 + written.dropFirst() }
        }

        private static let onsets: Set<String> = [
            "bl", "br", "cl", "cr", "dr", "dw", "fl", "fr", "gl", "gn", "gr", "kl", "kn", "kr",
            "pl", "pr", "ps", "qu", "sc", "sk", "sl", "sm", "sn", "sp", "sq", "st", "sw", "tr",
            "ts", "tw", "wr",
        ]

        // ADR 0008 D62
        private static let letterNames: [Character: [String]] = [
            "b": ["be", "bee"], "c": ["see", "sea", "cee"], "d": ["dee"], "f": ["ef", "eff"],
            "g": ["gee"], "j": ["jay"], "k": ["kay"], "l": ["el"], "m": ["em"], "n": ["en"],
            "p": ["pee"], "q": ["cue"], "r": ["ar"], "s": ["es"], "t": ["tee", "tea"],
            "v": ["vee"], "x": ["ex"], "z": ["zee", "zed"],
        ]
    }
}

extension ClosedRange {
    fileprivate func contains(_ other: ClosedRange) -> Bool {
        lowerBound <= other.lowerBound && other.upperBound <= upperBound
    }
}
