import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazWriting

// ADR 0008 D141
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
nonisolated struct RulesBenchmark {
    static let english = Locale(identifier: "en_US")
    static let plain = [
        "the", "plan", "for", "next", "week", "is", "to", "send", "notes", "about", "our",
        "meeting", "and", "then", "we", "can", "look", "at", "what", "people", "said", "before",
        "they", "leave", "today", "with", "some", "time", "left", "over",
    ]

    static func name(_ number: Int) -> String {
        let starts = ["br", "k", "v", "t", "dr", "m", "z", "l", "f", "n", "pl", "s", "g"]
        let vowels = ["a", "e", "i", "o", "u"]
        let ends = ["l", "n", "r", "sk", "x", "m", "t"]
        var rest = number
        var word = ""
        for _ in 0..<3 {
            word += starts[rest % starts.count]
            rest /= starts.count
            word += vowels[(rest + number) % vowels.count]
        }
        word += ends[number % ends.count]
        var tail = number / 2197
        while tail > 0 {
            word += vowels[tail % vowels.count] + ends[tail % ends.count]
            tail /= vowels.count
        }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    static func rules(_ count: Int) -> TextRules {
        let words = (0..<count).map(name)
        let replacements = (0..<(count / 5)).map { index in
            Replacement(
                spoken: name(index + 200_000).lowercased() + (index % 2 == 0 ? "" : " plan"),
                written: name(index + 300_000))
        }
        return TextRules(
            vocabulary: Vocabulary(words: words, replacements: replacements), reach: [])
    }

    static func text(_ count: Int, every: Int, of size: Int) -> String {
        var words: [String] = []
        for index in 0..<count {
            var word = plain[(index * 7 + index / 30) % plain.count]
            if every > 0, index % every == every - 1 {
                word = name((index * 31) % size).lowercased()
                word = String(word.dropLast()) + (word.last == "l" ? "ll" : "\(word.last!)")
            }
            if index % 12 == 0 { word = word.prefix(1).uppercased() + word.dropFirst() }
            if index % 12 == 11 { word += "." }
            words.append(word)
        }
        return words.joined(separator: " ")
    }

    static let screen = ScreenWords(
        text: (0..<400).map { "see \(name($0 + 100_000)) and \(name($0 + 100_000))" }
            .joined(separator: "\n"))

    @discardableResult
    static func bench<T>(_ label: String, _ times: Int = 7, _ body: () -> T) -> T {
        let clock = ContinuousClock()
        var last: T?
        var kept: [Double] = []
        for _ in 0..<times {
            let took = clock.measure { last = body() }.components
            kept.append(Double(took.seconds) * 1000 + Double(took.attoseconds) / 1e15)
        }
        kept.sort()
        print(
            "BENCH \(label): median \(String(format: "%.3f", kept[kept.count / 2])) ms, "
                + "worst \(String(format: "%.3f", kept[kept.count - 1])) ms")
        return last!
    }

    @Test func aFirstUse() {
        Self.bench("first use, common words then again", 1) { CommonWords.contains("plan") }
        Self.bench("first use, everyday words", 1) { EverydayWords.load() }
        Self.bench("screen words, 400 lines") { ScreenWords(text: Self.manyLines) }
    }

    static let manyLines = (0..<400).map { "see \(name($0)) and \(name($0))" }
        .joined(separator: "\n")

    @Test(arguments: [50, 1_000, 2_000, 10_000])
    func pressAndRelease(_ size: Int) {
        let vocabulary = Self.rules(size).vocabulary
        let rules = Self.bench("text rules value, \(size) entries") {
            TextRules(vocabulary: vocabulary, reach: [])
        }
        let plain = Self.bench("press: build matcher, \(size) entries") {
            rules.dictionary(for: Self.english, expandsSnippets: true)!
        }
        let withScreen = Self.bench("release: build matcher with screen, \(size) entries") {
            rules.dictionary(for: Self.english, screen: Self.screen, expandsSnippets: true)!
        }
        Self.bench("shaper build, \(size) entries") { rules.shaper(expandsSnippets: true) }
        for count in [30, 1_000, 2_000, 10_000] {
            if count == 10_000, size == 50 || size == 2_000 { continue }
            let times = count == 10_000 ? 3 : 5
            let tag = "\(count) words, \(size) entries"
            let heard = Self.text(count, every: 20, of: size)
            let shaper = rules.shaper(expandsSnippets: true)
            Self.bench("release: whole, \(tag)", times) {
                let again = TextRules(vocabulary: vocabulary, reach: [])
                let built = again.dictionary(
                    for: Self.english, screen: Self.screen, expandsSnippets: true)!
                _ = TextRules.changedWords(plain.correct(heard), built.correct(heard))
                let cleaned = Shaper.cleaned(heard, mode: .dictate, locale: Self.english)
                return again.take(cleaned: cleaned, mode: .dictate, dictionary: built)
            }
            let cleaned = Self.bench("release: cleanup, \(tag)", times) {
                Shaper.cleaned(heard, mode: .dictate, locale: Self.english)
            }
            let corrected = Self.bench("release: matcher on shaped, \(tag)", times) {
                withScreen.correct(cleaned)
            }
            Self.bench("release: matcher on string, \(tag)", times) { withScreen.correct(heard) }
            Self.bench("release: commands, \(tag)", times) { SpokenCommands.apply(corrected) }
            Self.bench("release: commands and replacements, \(tag)", times) {
                shaper.shape(corrected, mode: .dictate)
            }
            Self.bench("release: replacements on string, \(tag)", times) { shaper.expand(heard) }
            let index = FirstWords(rules.replacements)
            Self.bench("candidate: replacements by first word, \(tag)", times) {
                index.hits(in: heard)
            }
            let shaped = shaper.shape(corrected, mode: .dictate)
            Self.bench("paste: spoken list, \(shaped.spans.count) spans, \(tag)", times) {
                SpokenLists.laidOut(shaped, mode: .dictate, locale: Self.english)
            }
        }
    }

    struct FirstWords {
        var rules: [String: [[String]]] = [:]

        init(_ replacements: [Replacement]) {
            for replacement in replacements {
                let words = TextToken.tokenize(replacement.spoken[...]).filter(\.isWord)
                    .map { $0.text.lowercased() }
                rules[words[0], default: []].append(words)
            }
        }

        func hits(in text: String) -> Int {
            let tokens = TextToken.tokenize(text[...]).filter(\.isWord).map { $0.text.lowercased() }
            return tokens.indices.reduce(0) { sum, index in
                let found = rules[tokens[index]] ?? []
                return sum
                    + (found.contains { tokens[index...].starts(with: $0) } ? 1 : 0)
            }
        }
    }

    @Test(arguments: [500, 1_000, 2_000, 4_000])
    func manySpans(_ count: Int) {
        let matcher = Self.rules(1_000).dictionary(for: Self.english, expandsSnippets: true)!
        let heard = Self.text(count, every: 4, of: 1_000)
        let shaped = ShapedText(heard: heard)
        let tag = "\(count) words, every 4th corrected"
        Self.bench("spans: matcher on string, \(tag)", 5) { matcher.correct(heard) }
        let once = Self.bench("spans: matcher on shaped, \(tag)", 5) { matcher.correct(shaped) }
        let twice = Self.bench("spans: commands over \(once.spans.count) spans, \(tag)", 5) {
            SpokenCommands.apply(once)
        }
        Self.bench("spans: list, \(tag)", 5) {
            SpokenLists.laidOut(twice, mode: .dictate, locale: Self.english)
        }
        let fillers = heard.replacingOccurrences(of: " the ", with: " um the the ")
        Self.bench("spans: cleanup with fillers, \(tag)", 5) {
            Shaper.cleaned(fillers, mode: .dictate, locale: Self.english)
        }
        let numbers = heard.replacingOccurrences(of: " the ", with: " 42 ")
        Self.bench("spans: matcher with digits, \(tag)", 5) { matcher.correct(numbers) }
        let list = "First, open it. Second, " + heard.replacingOccurrences(of: " and ", with: ", ")
        Self.bench("spans: list with marks, \(tag)", 5) {
            SpokenLists.laidOut(
                ShapedText(heard: list), mode: .dictate, locale: Self.english)
        }
    }

    @Test(arguments: [50, 1_000, 10_000])
    func meetingLine(_ size: Int) {
        let rules = Self.rules(size)
        let vocabulary = rules.vocabulary
        let kept = rules.lineDictionary(locale: Self.english, screen: Self.screen, reusing: nil)
        let heard = Self.text(12, every: 12, of: size)
        let meeting = UUID()
        Self.bench("line: whole, \(size) entries", 40) {
            let again = TextRules(vocabulary: vocabulary, reach: [])
            let dictionary = again.lineDictionary(
                locale: Self.english, screen: Self.screen, reusing: kept)
            return again.line(heard, dictionary: dictionary, meeting: meeting)
        }
        Self.bench("line: the rules value, \(size) entries", 40) {
            TextRules(vocabulary: vocabulary, reach: [])
        }
        Self.bench("line: both matchers, \(size) entries", 40) {
            _ = kept.plain?.correct(heard)
            return kept.withScreen?.correct(heard)
        }
        Self.bench("line: shaper build, \(size) entries", 40) {
            rules.shaper(expandsSnippets: false)
        }
        let shaper = rules.shaper(expandsSnippets: false)
        Self.bench("line: shaper run, \(size) entries", 40) {
            shaper.shapedLine(heard, dictionary: nil)
        }
    }

    @Test func aFixOverHistory() {
        let rule = Shaper(
            replacements: [Replacement(spoken: "zed bar", written: "Zedbar")], snippets: [])
        for takes in [1_000, 5_000] {
            let history = (0..<takes).map { _ in Self.text(40, every: 20, of: 1_000) }
            Self.bench("fix: one rule over \(takes) takes of 40 words", 3) {
                history.filter { rule.expand($0) != $0 }.count
            }
        }
    }
}
