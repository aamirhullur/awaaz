import AwaazCore
import Foundation

// ADR 0008 D112
/// Puts the person's dictionary words into a transcript from an engine that never saw them.
public struct DictionaryMatcher: Sendable {
    static let longestRun = 3
    static let spelledLetters = 2...5
    // ADR 0008 D19
    static let nearMissLetters = 4
    // ADR 0008 D20
    static let nearMissDistance = 0.25
    static let nearMissEdits = 2
    // ADR 0008 D21
    static let accentMissDistance = 0.6
    static let accentMissEdits = 3

    private typealias Sounds = [String: [(term: Int, form: String)]]

    private let terms: [Term]
    // ADR 0008 D22
    private let dictionaryCount: Int
    // ADR 0008 D23
    private let screenBySound: Sounds
    private let screenSeen: [String: Int]
    // ADR 0008 D156
    private let screenEveryday: Set<String>
    // ADR 0008 D157
    private let screenStanding: Set<String>
    /// The words this matcher took from the screen, as it writes them: a span written with one came from the screen.
    public let screenTerms: Set<String>
    // ADR 0008 D24
    private let byForm: [String: [Int]]
    private let bySound: Sounds
    // ADR 0008 D25
    private let byFoldedSound: Sounds
    // ADR 0008 D26
    private let written: Set<String>
    // ADR 0008 D27
    private let gluedTerms: [Int]
    // ADR 0008 D132
    private let heldLetters: Set<String>

    // ADR 0008 D111
    /// Creates a matcher for a dictionary's `words` and the written side of its `replacements`; capitals spelling the letters of a replacement's spoken side or of anything in `holding` stay as heard. A word without letters or digits is ignored, and a screen word the dictionary has, in any case, is the dictionary's.
    public init(
        words: [String], replacements: [Replacement] = [], holding: [String] = [],
        screen: ScreenWords = ScreenWords()
    ) {
        var seen = Set<String>()
        let dictionary = (words + replacements.map(\.written))
            .filter { seen.insert($0).inserted }.compactMap(Term.init)
        var known: [String: Int] = [:]
        for (index, term) in dictionary.enumerated() where term.wordCount == 1 {
            known[term.forms[0]] = known[term.forms[0]] ?? index
        }
        let fromScreen = screen.names.filter { known[$0.letters] == nil }
            .compactMap(Term.init)
        let terms = dictionary + fromScreen
        // ADR 0008 D156
        let onScreen = (screen.names + screen.everydayNames)
            .compactMap { known[$0.letters] }
        var byForm: [String: [Int]] = [:]
        var bySound: Sounds = [:]
        var byFoldedSound: Sounds = [:]
        for (index, term) in terms.enumerated() {
            for form in term.forms {
                byForm[form, default: []].append(index)
                // ADR 0008 D28
                // ADR 0008 D29
                guard index < dictionary.count, !term.isCommon, form.count >= Self.nearMissLetters
                else { continue }
                let sound = PhoneticKey.of(form)
                bySound[sound, default: []].append((index, form))
                if term.wordCount == 1 {
                    byFoldedSound[PhoneticKey.accentFolded(sound), default: []]
                        .append((index, form))
                }
            }
        }
        var screenBySound: Sounds = [:]
        for index in onScreen + Array(dictionary.count..<terms.count) {
            let form = terms[index].forms[0]
            guard terms[index].wordCount == 1, form.count >= Self.nearMissLetters else { continue }
            for key in Self.screenKeys(PhoneticKey.of(form)) {
                screenBySound[key, default: []].append((index, form))
            }
        }
        self.terms = terms
        dictionaryCount = dictionary.count
        self.screenBySound = screenBySound
        screenSeen = screen.seen
        screenEveryday = Set(screen.everydayNames.map(\.letters))
        screenStanding = screen.standing
        screenTerms = Set(fromScreen.map(\.text))
        self.byForm = byForm
        self.bySound = bySound
        self.byFoldedSound = byFoldedSound
        written = Set(terms.map(\.text))
        gluedTerms = dictionary.indices.filter { dictionary[$0].glued != nil }
        let spoken = (replacements.map(\.spoken) + holding).compactMap(Term.init)
        heldLetters = Set(
            (dictionary + spoken).map(\.parts).flatMap { parts -> [String] in
                (parts + [parts.joined()]).flatMap { part -> [String] in
                    part.count > 1 && part.hasSuffix("s")
                        ? [part, String(part.dropLast())] : [part]
                }
            })
    }

    // ADR 0008 D110
    /// Whether the matcher suits a take in `locale`: it runs on English takes only.
    public static func applies(to locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    /// `text` with every run the dictionary corrects replaced, left to right.
    public func correct(_ text: String) -> String {
        correct(ShapedText(heard: text)).text
    }

    // ADR 0017 D25
    /// `correct(_:)`, except that a word taken from the screen is put back as heard wherever `keeps` holds for the heard word and the screen word.
    public func correct(
        _ text: String, keeping keeps: (_ heard: String, _ screen: String) -> Bool
    ) -> String {
        let corrected = correct(ShapedText(heard: text))
        return corrected.spans.map { span in
            if case .matcher(let term) = span.origin, screenTerms.contains(term) {
                let heard = corrected.heardText(in: span.heardRange)
                if keeps(heard, term) { return heard }
            }
            return corrected.text(in: span.range)
        }
        .joined()
    }

    /// `correct(_:)` as a pass over shaped text: each dictionary word it writes is one span over the words it replaced.
    public func correct(_ text: ShapedText) -> ShapedText {
        guard !terms.isEmpty else { return text }
        return text.passed(through: corrected(Passage(text.text)).pieces)
    }

    private func corrected(_ passage: Passage) -> ShapedPieces {
        let words = passage.words
        let protected = writtenRuns(in: passage)
        // ADR 0008 D30
        let glued = words.indices.map {
            $0 + 1 < words.count && Self.glues(passage.separator(after: $0))
        }
        var matches: [Match] = []
        for first in words.indices where first == 0 || !glued[first - 1] {
            for last in first..<min(first + Self.spelledLetters.upperBound, words.count) {
                if last > first,
                    !Self.joins(passage.separator(after: last - 1)) || words[last - 1].isPossessive
                {
                    break
                }
                let run = Run(first...last, in: passage)
                if run.count > Self.longestRun, !run.spellsLetters { break }
                // ADR 0008 D31
                guard !glued[last], !Self.cuts(run.range, protected) else { continue }
                matches += lettersSaid(run, in: passage, before: passage.separator(after: last))
                if run.count <= Self.longestRun { matches += self.matches(for: run, in: passage) }
            }
        }
        var first = 0
        for last in words.indices where !glued[last] {
            // ADR 0008 D32
            if last > first, !protected[first].contains(last) {
                let run = Run(first...last, in: passage)
                matches += gluedMatches(run, in: passage) + dottedLetters(run, in: passage)
            }
            first = last + 1
        }
        return splice(chosen(matches, words: words.count), into: passage)
    }

    private func match(
        _ term: Int, _ run: Run, distance: Double, writing replacement: String? = nil,
        takesDot: Bool = false
    ) -> Match {
        Match(
            term: term, range: run.range,
            replacement: (replacement ?? terms[term].text(replacing: run)) + run.ending,
            distance: distance, takesDot: takesDot)
    }

    private func gluedMatches(_ run: Run, in passage: Passage) -> [Match] {
        let parts = passage.words[run.range].map(\.letters)
        let separators = run.range.dropLast().map { String(passage.separator(after: $0)) }
        return gluedTerms.compactMap { index in
            let term = terms[index]
            guard let glued = term.glued, glued.separators == separators,
                glued.parts != parts, zip(glued.parts, parts).contains(where: { $0.0 == $0.1 }),
                zip(glued.parts, parts).allSatisfy({ $0.0 == $0.1 || Self.soundsLike($0.1, $0.0) }),
                term.text(replacing: run) != run.source
            else { return nil }
            return match(index, run, distance: Self.miss(run.joined, term.forms[0]).distance)
        }
    }

    private func dottedLetters(_ run: Run, in passage: Passage) -> [Match] {
        guard run.range.dropLast().allSatisfy({ passage.separator(after: $0) == "." }) else {
            return []
        }
        let separator = passage.separator(after: run.range.upperBound)
        guard separator.first == "." else {
            return lettersSaid(run, in: passage, before: separator)
        }
        let gap = separator.dropFirst()
        let endsSentence = Self.dotEndsSentence(gap, next: passage.word(after: run.range))
        return lettersSaid(
            run, in: passage, before: gap, takesDot: gap.first != "." && !endsSentence)
    }

    // ADR 0008 D127
    private static func dotEndsSentence(_ gap: Substring, next: Word?) -> Bool {
        let rest = gap.drop { closers.contains($0) }
        guard rest.allSatisfy(\.isWhitespace) else { return false }
        guard let next else { return true }
        return rest.contains(where: \.isNewline) || next.text.first?.isUppercase == true
    }

    private static let closers: Set<Character> = [
        "\"", "'", ")", "]", "}", "\u{201D}", "\u{2019}",
    ]

    // ADR 0008 D131
    private static func beforeName(_ gap: Substring, next: Word?) -> Bool {
        !gap.isEmpty && gap.allSatisfy { $0 == " " || $0 == "\t" }
            && next?.text.first?.isUppercase == true
    }

    // ADR 0008 D130
    private static func standsAlone(_ range: ClosedRange<Int>, in passage: Passage) -> Bool {
        var neighbors: [(word: Int, separator: Substring)] = []
        if range.lowerBound > 0 {
            let before = range.lowerBound - 1
            neighbors.append((before, passage.separator(after: before)))
        }
        if range.upperBound + 1 < passage.words.count {
            neighbors.append((range.upperBound + 1, passage.separator(after: range.upperBound)))
        }
        return neighbors.allSatisfy { word, separator in
            let neighbor = passage.words[word]
            if joins(separator), neighbor.isCapitals, neighbor.letters.count == 1 { return false }
            return separator.contains(where: \.isWhitespace)
                || !(neighbor.letters.contains(where: \.isNumber)
                    || (separator.contains("-") && neighbor.text.first?.isLowercase == true))
        }
    }

    // ADR 0008 D125
    private func lettersSaid(
        _ run: Run, in passage: Passage, before gap: Substring, takesDot: Bool = false
    ) -> [Match] {
        guard run.spellsLetters, !CommonWords.contains(run.joined),
            !Self.wellKnownAcronyms.contains(run.joined), !heldLetters.contains(run.joined),
            Self.standsAlone(run.range, in: passage),
            !Self.beforeName(gap, next: passage.word(after: run.range))
        else { return [] }
        let said = Self.reading(of: run.joined)
        return (byForm[said] ?? []).filter { index in
            index < dictionaryCount && terms[index].wordCount == 1 && !terms[index].isCommon
                && terms[index].forms[0] == said
        }
        .map { index in
            let written = terms[index].text(
                replacing: run.source.prefix(1), startsSentence: run.startsSentence)
            return match(index, run, distance: 0, writing: written, takesDot: takesDot)
        }
    }

    // ADR 0008 D129
    private static let wellKnownAcronyms: Set<String> = [
        "acv", "adr", "adt", "agi", "arpu", "asr", "bau", "bdr", "cac", "cagr", "ccpa", "cdn",
        "cicd", "ciso", "cli", "clv", "cmo", "cna", "cogs", "cpm", "cpo", "crud", "csat", "csv",
        "cta", "cto", "dag", "dau", "dpa", "eda", "eks", "elt", "eod", "eow", "etl", "evp", "gcp",
        "gdpr", "gmv", "gpt", "grpc", "gtm", "hipaa", "hra", "iam", "icp", "irr", "json", "jwt",
        "kpi", "kyc", "ldap", "llm", "loi", "lsp", "ltv", "mcp", "mrr", "msa", "mttr", "nlp", "npm",
        "npx", "nrr", "ocr", "oidc", "okr", "orm", "ota", "otp", "pii", "plg", "pnpm", "prd", "pto",
        "pwa", "qbr", "qoq", "rds", "rfc", "rfp", "rfq", "roas", "rpc", "saml", "sdk", "sdr", "sla",
        "sli", "slo", "smb", "sop", "sre", "ssl", "sso", "svg", "svp", "tba", "tbd", "tcv", "tls",
        "tts", "uat", "udp", "uuid", "vpc", "wau", "yaml", "yoy", "zk",
    ]

    static func reading(of letters: String) -> String {
        letters.compactMap { letterSpellings[$0] }.joined()
    }

    // ADR 0008 D126
    private static let letterSpellings: [Character: String] = [
        "a": "a", "b": "bi", "c": "ci", "d": "di", "e": "e", "f": "ef", "g": "gi", "h": "ach",
        "i": "i", "j": "ja", "k": "ka", "l": "el", "m": "em", "n": "en", "o": "o", "p": "pi",
        "q": "cu", "r": "ar", "s": "es", "t": "ti", "u": "u", "v": "vi", "w": "dublu", "x": "ex",
        "y": "wy", "z": "zi",
    ]

    // ADR 0008 D34
    private static func soundsLike(_ heard: String, _ part: String) -> Bool {
        heard.count >= 3 && heard.allSatisfy(\.isLetter) && part.allSatisfy(\.isLetter)
            && heard.first == part.first && PhoneticKey.of(heard) == PhoneticKey.of(part)
            && syllables(heard) == syllables(part)
    }

    // ADR 0008 D35
    private func writtenRuns(in passage: Passage) -> [[Int]] {
        let words = passage.words
        return words.indices.map { first in
            (first..<min(first + Self.longestRun, words.count)).filter { last in
                written.contains(String(passage.text(in: first...last)))
            }
        }
    }

    private static func cuts(_ range: ClosedRange<Int>, _ protected: [[Int]]) -> Bool {
        (max(0, range.lowerBound - longestRun + 1)...range.upperBound).contains { first in
            protected[first].contains { last in
                let run = first...last
                return run.overlaps(range) && !(range.count > run.count && range.contains(run))
            }
        }
    }

    private func matches(for run: Run, in passage: Passage) -> [Match] {
        guard !run.isAllNumbers, !run.isSmallWords else { return [] }
        // ADR 0008 D36
        var spelled = byForm[run.joined] ?? []
        if run.spoken != run.joined {
            spelled += (byForm[run.spoken] ?? []).filter { !spelled.contains($0) }
        }
        var found = spelled.filter { spells($0, run) }.map { match($0, run, distance: 0) }
        if !run.isAllCommon, !run.hasNumber, run.joined.count >= Self.nearMissLetters {
            let sound = PhoneticKey.of(run.joined)
            found += nearMisses(
                bySound[sound], for: run, edits: Self.nearMissEdits, distance: Self.nearMissDistance
            )
            if run.count == 1 {
                found += nearMisses(
                    byFoldedSound[PhoneticKey.accentFolded(sound)], for: run,
                    edits: Self.accentMissEdits, distance: Self.accentMissDistance)
            }
        }
        return found + screenMatches(for: run, in: passage)
    }

    private func spells(_ index: Int, _ run: Run) -> Bool {
        let term = terms[index]
        guard term.text(replacing: run) != run.source,
            // ADR 0008 D37
            term.wordCount > 1 || !(term.isCommon || (run.count == 1 && run.isAllCommon)),
            // ADR 0008 D38
            run.joined == term.forms[0] || !run.isAllCommon
        else { return false }
        if index < dictionaryCount { return true }
        // ADR 0008 D39
        // ADR 0008 D157
        return run.count > 1
            && (screenStanding.contains(term.forms[0])
                || term.text.dropFirst().contains(where: \.isUppercase)
                || !EverydayWords.makeUp(run.source))
    }

    private func nearMisses(
        _ candidates: [(term: Int, form: String)]?, for run: Run, edits: Int, distance: Double
    ) -> [Match] {
        (candidates ?? []).compactMap { index, form in
            // ADR 0008 D40
            guard run.count <= terms[index].wordCount + 1,
                run.joined.filter(\.isNumber) == form.filter(\.isNumber)
            else { return nil }
            let miss = Self.miss(run.joined, form)
            guard miss.edits > 0, miss.edits <= edits, miss.distance <= distance else { return nil }
            return match(index, run, distance: miss.distance)
        }
    }

    // ADR 0008 D41
    private func screenMatches(for run: Run, in passage: Passage) -> [Match] {
        // ADR 0008 D42
        guard !screenBySound.isEmpty, run.count == 1, !run.hasNumber,
            run.joined.count >= Self.nearMissLetters, run.joined.allSatisfy(\.isLetter),
            !run.source.contains("'")
        else { return [] }
        let sound = PhoneticKey.of(run.joined)
        let heardAsName = run.source.first?.isUppercase == true && !run.startsSentence
        let followsName = Self.followsName(run.range.lowerBound, in: passage)
        var found: [Match] = []
        for (index, form) in Self.screenKeys(sound).flatMap({ screenBySound[$0] ?? [] }) {
            let term = terms[index]
            let fromDictionary = index < dictionaryCount
            // ADR 0008 D156
            guard fromDictionary || heardAsName || !screenEveryday.contains(form),
                // ADR 0008 D44
                Self.syllables(form) == Self.syllables(run.joined)
            else { continue }
            // ADR 0008 D43
            let isName =
                term.text.first?.isUppercase == true
                && term.text.dropFirst().allSatisfy { !$0.isLetter || $0.isLowercase }
            let sameLetter = form.first == run.joined.first
            if form == run.joined {
                guard isName, !run.isAllCommon else { continue }
            } else {
                guard !form.hasPrefix(run.joined), !run.joined.hasPrefix(form),
                    sameLetter || [form, run.joined].allSatisfy(Self.opensWithVowel)
                else { continue }
                if run.isAllCommon {
                    // ADR 0008 D45
                    // ADR 0008 D157
                    guard
                        PhoneticKey.accentFolded(PhoneticKey.of(form))
                            == PhoneticKey.accentFolded(sound), !followsName,
                        fromDictionary
                            || (isName && sameLetter
                                && (screenStanding.contains(form)
                                    || !EverydayWords.contains(run.joined)))
                    else { continue }
                } else {
                    guard screenSeen[run.joined, default: 0] * 2 < screenSeen[form, default: 0]
                    else { continue }
                }
            }
            let miss = Self.miss(run.joined, form)
            guard miss.edits <= Self.accentMissEdits, miss.distance <= Self.accentMissDistance,
                term.text(replacing: run) != run.source,
                !found.contains(where: { $0.term == index })
            else { continue }
            found.append(match(index, run, distance: 1 + miss.distance))
        }
        return found
    }

    private static func opensWithVowel(_ word: String) -> Bool {
        word.first.map { "aeiou".contains($0) } == true
    }

    // ADR 0008 D46
    private static func followsName(_ index: Int, in passage: Passage) -> Bool {
        guard index > 0, passage.separator(after: index - 1).allSatisfy(\.isWhitespace) else {
            return false
        }
        let previous = passage.words[index - 1].text
        if previous.lowercased().hasSuffix("'s") || previous.hasSuffix("s'") { return true }
        guard previous.first?.isUppercase == true, previous != "I", index > 1 else { return false }
        return !passage.separator(after: index - 2).contains { ".!?\n".contains($0) }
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
    private static func screenKeys(_ sound: String) -> Set<String> {
        Set([sound, PhoneticKey.accentFolded(sound), sound.filter { !"WHY".contains($0) }])
    }

    // ADR 0008 D49
    private func chosen(_ matches: [Match], words: Int) -> [Match] {
        var ends: [Int: [Int: [Int]]] = [:]
        for match in matches {
            ends[match.term, default: [:]][match.range.lowerBound, default: []]
                .append(match.range.upperBound)
        }
        let tightest = matches.filter { match in
            !match.range.contains { first in
                (ends[match.term]?[first] ?? []).contains { last in
                    last <= match.range.upperBound
                        && (first > match.range.lowerBound || last < match.range.upperBound)
                }
            }
        }
        let ranked = tightest.sorted {
            ($0.distance, $1.range.count, $0.range.lowerBound)
                < ($1.distance, $0.range.count, $1.range.lowerBound)
        }
        var taken = [Bool](repeating: false, count: words)
        var chosen: [Match] = []
        for match in ranked where !match.range.contains(where: { taken[$0] }) {
            for word in match.range { taken[word] = true }
            chosen.append(match)
        }
        return chosen.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private func splice(_ matches: [Match], into passage: Passage) -> ShapedPieces {
        let tokens = passage.tokens
        var output = ShapedPieces()
        var copied = 0
        for match in matches {
            let first = passage.words[match.range.lowerBound].token
            let last = passage.words[match.range.upperBound].token
            for token in tokens[copied..<first] {
                output.copy(token.text, at: token.range.lowerBound)
            }
            copied = last + 1
            var end = tokens[last].range.upperBound
            if match.takesDot { end += 1 }
            output.write(
                match.replacement, over: tokens[first].range.lowerBound..<end,
                origin: .matcher(term: terms[match.term].text))
            if match.takesDot {
                output.copy(tokens[copied].text.dropFirst(), at: end)
                copied += 1
            }
        }
        for token in tokens[copied...] { output.copy(token.text, at: token.range.lowerBound) }
        return output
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

    private static func miss(_ heard: String, _ form: String) -> (edits: Int, distance: Double) {
        let edits = editDistance(heard, form)
        return (edits, Double(edits) / Double(max(heard.count, form.count)))
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        editDistances(Array(a), Array(b))[b.count]
    }

    static func editDistances<Item: Equatable>(_ a: [Item], _ b: [Item]) -> [Int] {
        var previous = Array(0...b.count)
        var current = previous
        for (row, item) in a.enumerated() {
            current[0] = row + 1
            for (column, other) in b.enumerated() {
                current[column + 1] = min(
                    previous[column] + (item == other ? 0 : 1), previous[column + 1] + 1,
                    current[column] + 1)
            }
            swap(&previous, &current)
        }
        return previous
    }

    private struct Passage {
        let text: String
        let tokens: [TextToken]
        let words: [Word]

        init(_ text: String) {
            self.text = text
            let tokens = TextToken.tokenize(text[...])
            self.tokens = tokens
            // ADR 0008 D159
            var speller = NumberSpeller()
            words = tokens.indices.filter { tokens[$0].isWord }
                .map { Word(tokens[$0].text, token: $0, speller: &speller) }
        }

        func separator(after word: Int) -> Substring {
            let next = words[word].token + 1
            return next < tokens.count ? tokens[next].text : ""
        }

        func word(after range: ClosedRange<Int>) -> Word? {
            words.dropFirst(range.upperBound + 1).first
        }

        func text(in range: ClosedRange<Int>) -> Substring {
            text[words[range.lowerBound].text.startIndex..<words[range.upperBound].text.endIndex]
        }

        // ADR 0008 D33
        func startsSentence(at word: Int) -> Bool {
            let before = text[..<words[word].text.startIndex]
                .last { $0.isNewline || !$0.isWhitespace }
            return before.map { $0.isNewline || ".!?".contains($0) } ?? true
        }
    }

    // ADR 0008 D52
    private struct Word {
        let text: Substring
        let token: Int
        // ADR 0008 D53
        let letters: String
        // ADR 0008 D54
        let spoken: String
        let isNumber: Bool
        let isCommon: Bool
        let isSmall: Bool
        // ADR 0008 D55
        let isPossessive: Bool
        let isCapitals: Bool

        init(_ text: Substring, token: Int, speller: inout NumberSpeller) {
            self.text = text
            self.token = token
            let whole = text.lowercased()
            isPossessive = text.count > 3 && whole.hasSuffix("'s") && !CommonWords.contains(whole)
            let lowered = isPossessive ? String(whole.dropLast(2)) : whole
            isCapitals = text.dropLast(isPossessive ? 2 : 0).allSatisfy {
                $0.isASCII && $0.isUppercase
            }
            letters = lowered.filter(\.isLetterOrNumber)
            spoken = speller.spoken(letters)
            isNumber = lowered.allSatisfy(\.isNumber)
            isCommon = CommonWords.contains(lowered)
            isSmall = SmallWords.contains(lowered)
        }
    }

    private struct Run {
        let range: ClosedRange<Int>
        let source: Substring
        let ending: Substring
        let startsSentence: Bool
        let joined: String
        let spoken: String
        let isAllCommon: Bool
        let isAllNumbers: Bool
        let hasNumber: Bool
        let spellsLetters: Bool
        // ADR 0008 D158
        let isSmallWords: Bool

        var count: Int { range.count }

        init(_ range: ClosedRange<Int>, in passage: Passage) {
            let words = passage.words[range]
            let whole = passage.text(in: range)
            self.range = range
            ending = passage.words[range.upperBound].isPossessive ? whole.suffix(2) : ""
            source = whole.dropLast(ending.count)
            startsSentence = passage.startsSentence(at: range.lowerBound)
            let joined = words.map(\.letters).joined()
            let spellsLetters =
                words.allSatisfy(\.isCapitals)
                && DictionaryMatcher.spelledLetters.contains(joined.count)
                && (range.count == 1 || range.count == joined.count)
            self.joined = joined
            self.spellsLetters = spellsLetters
            spoken = words.map(\.spoken).joined()
            isAllCommon = words.allSatisfy(\.isCommon)
            isAllNumbers = words.allSatisfy(\.isNumber)
            hasNumber = words.contains(where: \.isNumber)
            isSmallWords = range.count > 1 && words.allSatisfy(\.isSmall) && !spellsLetters
        }
    }

    private struct Match {
        let term: Int
        let range: ClosedRange<Int>
        let replacement: String
        let distance: Double
        let takesDot: Bool
    }

    private struct Term: Sendable {
        let text: String
        let wordCount: Int
        // ADR 0008 D56
        let forms: [String]
        let isCommon: Bool
        let parts: [String]
        // ADR 0008 D57
        let adaptsCase: Bool
        // ADR 0008 D58
        let glued: (parts: [String], separators: [String])?

        init?(_ word: String) {
            let text = word.trimmingCharacters(in: .whitespacesAndNewlines)
            let tokens = TextToken.tokenize(text[...])
            let words = tokens.filter(\.isWord)
            let parts = words.map(\.text.letters)
            let written = parts.joined()
            guard !written.isEmpty else { return nil }
            let separators = tokens.filter { !$0.isWord }.map { String($0.text) }
            glued =
                words.count > 1 && tokens.first?.isWord == true && tokens.last?.isWord == true
                    && separators.allSatisfy({ DictionaryMatcher.glues($0[...]) })
                ? (parts, separators) : nil
            self.text = text
            self.parts = parts
            wordCount = words.count
            forms = [written] + Self.sounded(written)
            isCommon = words.count == 1 && CommonWords.contains(words[0].text.lowercased())
            adaptsCase = text == text.lowercased()
        }

        func text(replacing run: Run) -> String {
            text(replacing: run.source, startsSentence: run.startsSentence)
        }

        // ADR 0008 D59
        func text(replacing source: Substring, startsSentence: Bool) -> String {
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

extension StringProtocol {
    fileprivate var letters: String { lowercased().filter(\.isLetterOrNumber) }
}

extension ClosedRange {
    fileprivate func contains(_ other: ClosedRange) -> Bool {
        lowerBound <= other.lowerBound && other.upperBound <= upperBound
    }
}
