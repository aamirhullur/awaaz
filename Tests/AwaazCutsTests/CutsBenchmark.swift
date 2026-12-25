import AwaazCore
import Foundation
import Testing

@testable import AwaazCuts
@testable import AwaazWriting

// ADR 0019 D3
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct CutsBenchmark {
    static let plain = [
        "the", "plan", "for", "next", "week", "is", "to", "send", "notes", "about", "our",
        "meeting", "and", "then", "we", "can", "look", "at", "what", "people", "said", "before",
        "they", "leave", "today", "with", "some", "time", "left", "over",
    ]

    static func words(_ count: Int) -> [String] {
        (0..<count).map { index in
            let word = plain[(index * 7 + index / 30) % plain.count]
            return index % 12 == 0 ? word.capitalized : index % 12 == 11 ? word + "." : word
        }
    }

    @discardableResult
    static func bench<T>(_ label: String, _ times: Int = 5, _ body: () throws -> T) rethrows -> T {
        let clock = ContinuousClock()
        var last: T?
        var kept: [Double] = []
        for _ in 0..<times {
            let took = try clock.measure { last = try body() }.components
            kept.append(Double(took.seconds) * 1000 + Double(took.attoseconds) / 1e15)
        }
        kept.sort()
        print(
            "BENCH \(label): median \(String(format: "%.3f", kept[kept.count / 2])) ms, "
                + "worst \(String(format: "%.3f", kept[kept.count - 1])) ms")
        return last!
    }

    @Test(arguments: [30, 250, 500, 1_000, 2_000, 10_000])
    func cutting(_ count: Int) throws {
        let words = Self.words(count)
        let text = words.joined(separator: " ")
        let tokenizer = try Fixture.tokenizer()
        let cut = Self.bench("cuts: read words, \(count) words") { CutWords(text) }
        let tagger = try Fixture.tagger { ids in [Float](repeating: 0, count: ids.count) }
        Self.bench("cuts: chunks with tokens, \(count) words", 3) {
            cut.segments.flatMap { try! tagger.chunks(of: $0, in: cut, by: .now + .seconds(600)) }
        }
        Self.bench("cuts: tokens, no model, whole pass, \(count) words", 3) {
            try! tagger.cuts(in: cut, by: .now + .seconds(600))
        }
        Self.bench("cuts: encode every word, \(count) words", 3) {
            words.map { tokenizer.encode($0, spaced: true).count }
        }
        Self.bench("candidate: encode each distinct word once, \(count) words", 3) {
            var kept: [String: Int] = [:]
            return words.map { word in
                if let known = kept[word] { return known }
                let made = tokenizer.encode(word, spaced: true).count
                kept[word] = made
                return made
            }
        }
        let names = (0..<93).map { "[unused\($0)]" }
        Self.bench("split: the added-token searches, \(count) words", 3) {
            words.reduce(0) { sum, word in
                let rest = Substring(" " + word)
                return sum + names.count { rest.range(of: $0) != nil }
            }
        }
        Self.bench("split: the regex, \(count) words", 3) {
            words.reduce(0) { sum, word in
                let pieces =
                    #/'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+/#
                    .matchingSemantics(.unicodeScalar)
                return sum + Substring(" " + word).matches(of: pieces).count
            }
        }
        let marked = Set(stride(from: 5, to: count, by: 25))
        Self.bench("cuts: reasons for \(marked.count) cuts, \(count) words", 3) {
            CutReason.reasoned(marked, in: words[...])
        }
        let shaped = ShapedText(heard: text)
        Self.bench("cuts: taking \(marked.count) out, \(count) words", 3) {
            shaped.cutting(words: marked)
        }
        Self.bench("cuts: comparing commands, \(count) words", 3) {
            SpokenCommands.commands(in: text) == SpokenCommands.commands(in: text)
        }
    }
}
