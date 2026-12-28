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

    private let terms: [Term]
    // ADR 0008 D22
    private let dictionaryCount: Int
    // ADR 0008 D23
    private let screenBySound: [String: [(term: Int, form: String)]]
    private let screenSeen: [String: Int]
    // ADR 0008 D156
    private let screenEveryday: Set<String>
    // ADR 0008 D157
    private let screenStanding: Set<String>
    /// The words this matcher took from the screen, as it writes them: a span written with one came from the screen.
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
    // ADR 0008 D132
    private let heldLetters: Set<String>

    /// Creates a matcher for the dictionary `words`. A word without letters or digits is ignored.
    public init(words: [String]) {
        self.init(words: words, screen: ScreenWords())
    }

    /// Creates a matcher for the dictionary `words` and the words on screen; a screen word the dictionary has, in any case, is the dictionary's.
    public init(words: [String], screen: ScreenWords) {
        self.init(words: words, spoken: [], screen: screen)
    }

    // ADR 0008 D111
    /// Creates a matcher for a dictionary's `words` and the written side of its `replacements`; capitals spelling the letters of a replacement's spoken side or of anything in `holding` stay as heard.
    public init(
        words: [String], replacements: [Replacement], holding: [String] = [],
        screen: ScreenWords = ScreenWords()
    ) {
        var seen = Set<String>()
        self.init(
            words: (words + replacements.map(\.written)).filter { seen.insert($0).inserted },
            spoken: replacements.map(\.spoken) + holding, screen: screen)
    }

    private init(words: [String], spoken: [String], screen: ScreenWords) {
        let dictionary = words.compactMap(Term.init)
        var known: [String: Int] = [:]
        for (index, term) in dictionary.enumerated() where term.wordCount == 1 {
            known[term.forms[0]] = known[term.forms[0]] ?? index
        }
        let fromScreen = screen.names.filter { known[Self.letters(of: $0)] == nil }
            .compactMap(Term.init)
        let terms = dictionary + fromScreen
        // ADR 0008 D156
        let onScreen = (screen.names + screen.everydayNames)
            .compactMap { known[Self.letters(of: $0)] }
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
        screenEveryday = Set(screen.everydayNames.map(Self.letters(of:)))
        screenStanding = screen.standing
        screenTerms = Set(fromScreen.map(\.text))
        self.byForm = byForm
        self.bySound = bySound
        self.byFoldedSound = byFoldedSound
        written = Set(terms.map(\.text))
        gluedTerms = dictionary.indices.filter { dictionary[$0].glued != nil }
        heldLetters = Self.heldLetters(dictionary.map(\.parts) + spoken.map(Self.parts(of:)))
    }

    private static func parts(of entry: String) -> [String] {
        TextToken.tokenize(entry[...]).filter(\.isWord).map { letters(of: String($0.text)) }
    }

    private static func heldLetters(_ entries: [[String]]) -> Set<String> {
        var held = Set<String>()
        for parts in entries {
            for part in parts + [parts.joined()] where !part.isEmpty {
                held.insert(part)
                if part.count > 1, part.hasSuffix("s") { held.insert(String(part.dropLast())) }
            }
        }
        return held
    }

    // ADR 0008 D110
    /// Whether the matcher suits a take in `locale`: it runs on English takes only.
    public static func applies(to locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    /// `text` with every run the dictionary corrects replaced, left to right.
    public func correct(_ text: String) -> String {
        guard !terms.isEmpty, !text.isEmpty else { return text }
        return corrected(text).text
    }

    /// `correct(_:)` as a pass over shaped text: each dictionary word it writes is one span over the words it replaced.
    public func correct(_ text: ShapedText) -> ShapedText {
        guard !terms.isEmpty, !text.text.isEmpty else { return text }
        return text.passed(through: corrected(text.text).pieces)
    }

    private func corrected(_ text: String) -> ShapedPieces {
        let tokens = TextToken.tokenize(text[...])
        let words = tokens.indices.filter { tokens[$0].isWord }
        let matches = self.matches(in: text, tokens: tokens, words: words)
        return splice(
            chosen(matches, words: words.count), into: tokens, words: words, over: tokens.indices)
    }

    // ADR 0008 D159
    func correct(
        _ text: String, after cut: SettledCut
    ) -> (settled: String, open: String, next: SettledCut) {
        guard !terms.isEmpty else { return ("", text, cut) }
        let place = { text.utf8.index(text.startIndex, offsetBy: $0) }
        let tokens = TextToken.tokenize(text[place(cut.context)...])
        let words = tokens.indices.filter { tokens[$0].isWord }
        let start = place(cut.start)
        let first = words.firstIndex { tokens[$0].text.startIndex >= start } ?? words.count
        let from = cut.start == 0 ? 0 : words[first]
        let found = self.matches(in: text, tokens: tokens, words: words)
            .filter { $0.range.lowerBound >= first }
        let chosen = self.chosen(found, words: words.count)
        var next = words.count - SettledCut.wordsAfter
        while next > first, next >= SettledCut.wordsBefore,
            !tokens[words[next] - 1].text.contains(where: \.isWhitespace)
                || found.contains(where: {
                    $0.range.lowerBound < next && next <= $0.range.upperBound
                })
        {
            next -= 1
        }
        guard next > first, next >= SettledCut.wordsBefore else {
            let open = splice(chosen, into: tokens, words: words, over: from..<tokens.count)
            return ("", open.text, cut)
        }
        let settled = splice(
            chosen.filter { $0.range.upperBound < next }, into: tokens, words: words,
            over: from..<words[next])
        let open = splice(
            chosen.filter { $0.range.lowerBound >= next }, into: tokens, words: words,
            over: words[next]..<tokens.count)
        let offset = { (word: Int) in
            text.utf8.distance(from: text.startIndex, to: tokens[words[word]].text.startIndex)
        }
        return (
            settled.text, open.text,
            SettledCut(
                context: offset(next - SettledCut.wordsBefore), start: offset(next),
                reach: offset(next + SettledCut.wordsAfter - 1),
                written: cut.written + settled.text.utf8.count)
        )
    }

    private func matches(in text: String, tokens: [TextToken], words: [Int]) -> [Match] {
        let protected = writtenRuns(words, in: tokens)
        // ADR 0008 D30
        let glued = words.indices.dropLast().map { Self.glues(tokens[words[$0] + 1].text) }
        let compared = words.map { Word(tokens[$0].text) }
        var matches: [Match] = []
        for first in words.indices where first == 0 || !glued[first - 1] {
            var run = Run()
            for last in first..<min(first + Self.spelledLetters.upperBound, words.count) {
                if last > first,
                    !Self.joins(tokens[words[last] - 1].text) || compared[last - 1].isPossessive
                {
                    break
                }
                run.append(compared[last])
                if run.count > Self.longestRun, !run.spellsLetters { break }
                if last < glued.count, glued[last] { continue }
                let start = tokens[words[first]].text.startIndex
                let end = tokens[words[last]].text.endIndex
                let range = first...last
                // ADR 0008 D31
                guard !Self.cuts(range, protected) else { continue }
                let source = text[start..<end]
                let ending = run.isPossessive ? source.suffix(2) : ""
                let heard = source.dropLast(ending.count)
                let startsSentence = Self.startsSentence(at: start, in: text)
                var found =
                    run.spellsLetters
                        && Self.standsAlone(range, compared, words: words, tokens: tokens)
                        && !Self.beforeName(last, words: words, tokens: tokens)
                    ? lettersSaid(run, source: heard, range: range, startsSentence: startsSentence)
                    : []
                if run.count <= Self.longestRun {
                    found += self.matches(
                        for: run, source: heard, range: range, startsSentence: startsSentence,
                        followsName: Self.followsName(first, words: words, tokens: tokens))
                }
                matches += found.map {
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
                if !protected[first].contains(last) {
                    matches += gluedMatches(
                        first...last, compared, words: words, tokens: tokens, in: text)
                    matches += dottedLetters(
                        first...last, compared, words: words, tokens: tokens, in: text)
                }
            }
            first = last + 1
        }
        return matches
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

    private func dottedLetters(
        _ range: ClosedRange<Int>, _ compared: [Word], words: [Int], tokens: [TextToken],
        in text: String
    ) -> [Match] {
        guard range.dropLast().allSatisfy({ tokens[words[$0] + 1].text == "." }),
            Self.standsAlone(range, compared, words: words, tokens: tokens)
        else { return [] }
        let after = words[range.upperBound] + 1
        let separator = after < tokens.count ? tokens[after].text : ""
        let next = tokens.dropFirst(after + 1).first
        let gap = separator.first == "." ? separator.dropFirst() : separator
        guard !Self.beforeName(gap, next: next) else { return [] }
        var run = Run()
        for index in range { run.append(compared[index]) }
        let start = tokens[words[range.lowerBound]].text.startIndex
        let source = text[start..<tokens[words[range.upperBound]].text.endIndex]
        let takesDot =
            separator.first == "." && separator.dropFirst().first != "."
            && !Self.dotEndsSentence(separator, next: next)
        return lettersSaid(
            run, source: source, range: range,
            startsSentence: Self.startsSentence(at: start, in: text)
        ).map { match in
            var match = match
            match.takesDot = takesDot
            return match
        }
    }

    // ADR 0008 D127
    private static func dotEndsSentence(_ separator: Substring, next: TextToken?) -> Bool {
        let rest = separator.dropFirst().drop { closers.contains($0) }
        guard rest.allSatisfy(\.isWhitespace) else { return false }
        guard let next else { return true }
        return rest.contains(where: \.isNewline) || next.text.first?.isUppercase == true
    }

    private static let closers: Set<Character> = [
        "\"", "'", ")", "]", "}", "\u{201D}", "\u{2019}",
    ]

    // ADR 0008 D131
    private static func beforeName(_ gap: Substring, next: TextToken?) -> Bool {
        !gap.isEmpty && gap.allSatisfy { $0 == " " || $0 == "\t" }
            && next?.text.first?.isUppercase == true
    }

    private static func beforeName(_ last: Int, words: [Int], tokens: [TextToken]) -> Bool {
        let after = words[last] + 1
        guard after < tokens.count else { return false }
        return beforeName(tokens[after].text, next: tokens.dropFirst(after + 1).first)
    }

    // ADR 0008 D130
    private static func standsAlone(
        _ range: ClosedRange<Int>, _ compared: [Word], words: [Int], tokens: [TextToken]
    ) -> Bool {
        var neighbors: [(word: Int, separator: Substring)] = []
        if range.lowerBound > 0 {
            neighbors.append((range.lowerBound - 1, tokens[words[range.lowerBound] - 1].text))
        }
        if range.upperBound + 1 < words.count {
            neighbors.append((range.upperBound + 1, tokens[words[range.upperBound] + 1].text))
        }
        return neighbors.allSatisfy { word, separator in
            let neighbor = compared[word]
            let isLetter = neighbor.isCapitals && neighbor.letters.count == 1
            let isJoined = !separator.contains(where: \.isWhitespace)
            let hasDigit = neighbor.letters.contains(where: \.isNumber)
            let isLowercase = tokens[words[word]].text.first?.isLowercase == true
            return !(joins(separator) && isLetter) && !(isJoined && hasDigit)
                && !(isJoined && separator.contains("-") && isLowercase)
        }
    }

    // ADR 0008 D125
    private func lettersSaid(
        _ run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool
    ) -> [Match] {
        guard run.spellsLetters, !CommonWords.contains(run.joined),
            !Self.wellKnownAcronyms.contains(run.joined), !heldLetters.contains(run.joined)
        else { return [] }
        let said = Self.reading(of: run.joined)
        return (byForm[said] ?? []).filter { index in
            index < dictionaryCount && terms[index].wordCount == 1 && !terms[index].isCommon
                && terms[index].forms[0] == said
        }
        .map { index in
            let written = terms[index].text(
                replacing: source.prefix(1), startsSentence: startsSentence)
            return Match(term: index, range: range, replacement: written, distance: 0)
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
    private func writtenRuns(_ words: [Int], in tokens: [TextToken]) -> [[Int]] {
        var lasts = [[Int]](repeating: [], count: words.count)
        for first in words.indices {
            var source = ""
            for last in first..<min(first + Self.longestRun, words.count) {
                if last > first { source += tokens[words[last] - 1].text }
                source += tokens[words[last]].text
                if written.contains(source) { lasts[first].append(last) }
            }
        }
        return lasts
    }

    private static func cuts(_ range: ClosedRange<Int>, _ protected: [[Int]]) -> Bool {
        (max(0, range.lowerBound - longestRun + 1)...range.upperBound).contains { first in
            protected[first].contains { last in
                let run = first...last
                return run.overlaps(range) && !(range.count > run.count && range.contains(run))
            }
        }
    }

    private func matches(
        for run: Run, source: Substring, range: ClosedRange<Int>, startsSentence: Bool,
        followsName: Bool
    ) -> [Match] {
        guard !run.isAllNumbers, !run.isSmallWords else { return [] }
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
            if index >= dictionaryCount {
                // ADR 0008 D39
                guard run.count > 1 else { continue }
                // ADR 0008 D157
                guard
                    screenStanding.contains(term.forms[0])
                        || term.text.dropFirst().contains(where: \.isUppercase)
                        || !EverydayWords.makeUp(source)
                else { continue }
            }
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
        let heardAsName = source.first?.isUppercase == true && !startsSentence
        var found: [Match] = []
        for (index, form) in keys.flatMap({ screenBySound[$0] ?? [] }) {
            let term = terms[index]
            let fromDictionary = index < dictionaryCount
            // ADR 0008 D156
            guard fromDictionary || heardAsName || !screenEveryday.contains(form) else { continue }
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
                    // ADR 0008 D157
                    guard
                        fromDictionary || screenStanding.contains(form)
                            || !EverydayWords.contains(run.joined)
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
    private func chosen(_ matches: [Match], words: Int) -> [Match] {
        var ends: [Spot: [Int]] = [:]
        for match in matches {
            ends[Spot(term: match.term, first: match.range.lowerBound), default: []]
                .append(match.range.upperBound)
        }
        let tightest = matches.filter { match in
            !match.range.contains { first in
                (ends[Spot(term: match.term, first: first)] ?? []).contains { last in
                    last <= match.range.upperBound
                        && (first > match.range.lowerBound || last < match.range.upperBound)
                }
            }
        }
        let ranked = tightest.sorted { lhs, rhs in
            if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
            if lhs.range.count != rhs.range.count { return lhs.range.count > rhs.range.count }
            return lhs.range.lowerBound < rhs.range.lowerBound
        }
        var taken = [Bool](repeating: false, count: words)
        var chosen: [Match] = []
        for match in ranked where !match.range.contains(where: { taken[$0] }) {
            for word in match.range { taken[word] = true }
            chosen.append(match)
        }
        return chosen.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private struct Spot: Hashable {
        let term: Int
        let first: Int
    }

    private func splice(
        _ matches: [Match], into tokens: [TextToken], words: [Int], over range: Range<Int>
    ) -> ShapedPieces {
        var offsets = [0]
        for token in tokens {
            offsets.append(offsets[offsets.count - 1] + token.text.utf16.count)
        }
        var output = ShapedPieces()
        var index = range.lowerBound
        var pending = matches[...]
        while index < range.upperBound {
            if let match = pending.first, words[match.range.lowerBound] == index {
                let end = words[match.range.upperBound] + 1
                let dot = match.takesDot ? 1 : 0
                output.write(
                    match.replacement, over: offsets[index]..<(offsets[end] + dot),
                    origin: .matcher(term: terms[match.term].text))
                if match.takesDot {
                    output.copy(tokens[end].text.dropFirst(), at: offsets[end] + dot)
                }
                index = end + dot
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
        let isSmall: Bool
        // ADR 0008 D55
        let isPossessive: Bool
        let isCapitals: Bool

        init(_ text: Substring) {
            let whole = text.lowercased()
            isPossessive = text.count > 3 && whole.hasSuffix("'s") && !CommonWords.contains(whole)
            let lowered = isPossessive ? String(whole.dropLast(2)) : whole
            isCapitals = text.dropLast(isPossessive ? 2 : 0).allSatisfy {
                $0.isASCII && $0.isUppercase
            }
            letters = lowered.filter { $0.isLetter || $0.isNumber }
            spoken = Self.spoken(letters)
            isNumber = lowered.allSatisfy(\.isNumber)
            isCommon = CommonWords.contains(lowered)
            isSmall = SmallWords.contains(lowered)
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
        private var isAllSmall = true
        var isAllNumbers = true
        var hasNumber = false
        var isPossessive = false
        var isCapitals = true

        var spellsLetters: Bool {
            isCapitals && DictionaryMatcher.spelledLetters.contains(joined.count)
                && (count == 1 || count == joined.count)
        }

        // ADR 0008 D158
        var isSmallWords: Bool { count > 1 && isAllSmall && !spellsLetters }

        mutating func append(_ word: Word) {
            count += 1
            isPossessive = word.isPossessive
            joined += word.letters
            spoken += word.spoken
            isAllCommon = isAllCommon && word.isCommon
            isAllSmall = isAllSmall && word.isSmall
            isAllNumbers = isAllNumbers && word.isNumber
            hasNumber = hasNumber || word.isNumber
            isCapitals = isCapitals && word.isCapitals
        }
    }

    private struct Match {
        let term: Int
        let range: ClosedRange<Int>
        let replacement: String
        let distance: Double
        var takesDot = false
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
            self.parts = parts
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
