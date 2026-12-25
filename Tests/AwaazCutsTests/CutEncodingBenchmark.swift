import AwaazCore
import Foundation
import Testing

@testable import AwaazCuts
@testable import AwaazWriting

// ADR 0019 D3
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct CutEncodingBenchmark {
    static func varied(_ count: Int) -> [String] {
        let starts = ["br", "k", "v", "t", "dr", "m", "z", "l", "f", "n", "pl", "s", "g"]
        let ends = ["al", "en", "ir", "osk", "ux", "am", "et"]
        return CutsBenchmark.words(count).enumerated().map { index, word in
            switch index % 5 {
            case 0: word + starts[index % 13] + ends[index % 7]
            case 1 where index % 3 == 0: "it's"
            case 2 where index % 4 == 0: "\(index)"
            case 3 where index % 6 == 0: "caf\u{E9},"
            default: word
            }
        }
    }

    static func scanned(_ text: Substring) -> [Substring]? {
        guard text.utf8.allSatisfy({ $0 < 0x80 && $0 != UInt8(ascii: "'") }) else { return nil }
        let units = text.utf8
        func kind(_ byte: UInt8) -> Int {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A: 1
            case 0x30...0x39: 2
            case 0x20, 0x09...0x0D: 0
            default: 3
            }
        }
        var pieces: [Substring] = []
        var start = units.startIndex
        while start < units.endIndex {
            var end = start
            if units[start] == 0x20 { end = units.index(after: start) }
            guard end < units.endIndex, kind(units[end]) != 0 else { return nil }
            let wanted = kind(units[end])
            while end < units.endIndex, kind(units[end]) == wanted { end = units.index(after: end) }
            pieces.append(text[start..<end])
            start = end
        }
        return pieces
    }

    @Test(arguments: [30, 250, 500, 1_000, 2_000])
    func splitting(_ count: Int) {
        let words = Self.varied(count).map { Substring(" " + $0) }
        let present = CutsBenchmark.bench("regex: made for each word, \(count) words") {
            words.map { word in
                let pieces =
                    #/'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+/#
                    .matchingSemantics(.unicodeScalar)
                return word.matches(of: pieces).map { word[$0.range] }
            }
        }
        let kept =
            #/'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+/#
            .matchingSemantics(.unicodeScalar)
        let once = CutsBenchmark.bench("candidate: regex made once, \(count) words") {
            words.map { word in word.matches(of: kept).map { word[$0.range] } }
        }
        let byHand = CutsBenchmark.bench("candidate: plain scan, else kept regex, \(count) words") {
            words.map { word in
                Self.scanned(word) ?? word.matches(of: kept).map { word[$0.range] }
            }
        }
        #expect(present == once)
        #expect(present == byHand)
    }

    @Test(arguments: [100, 300, 400, 500, 600, 800, 1_000, 1_500, 2_500])
    func theRealBudget(_ count: Int) throws {
        let text = CutWords(Self.varied(count).joined(separator: " "))
        let tagger = try Fixture.tagger { ids in [Float](repeating: 0, count: ids.count) }
        var stopped = 0
        CutsBenchmark.bench("budget 150 ms, free model, \(count) words") {
            if (try? tagger.cuts(in: text, by: .now + .milliseconds(150))) == nil { stopped += 1 }
        }
        print("BENCH budget 150 ms, free model, \(count) words: dropped \(stopped) of 5")
    }
}
