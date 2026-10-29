import Foundation
import Testing

@testable import AwaazParakeet

@Suite struct RollingPassTests {
    typealias Token = RollingPass.Token

    /// "we use it. And then" with a period, then "And then" after a pause at 2.0 s.
    private let tokens = [
        Token(text: " we", start: 0.4, end: 0.6), Token(text: " use", start: 0.6, end: 0.9),
        Token(text: " it", start: 0.9, end: 1.2), Token(text: ".", start: 1.2, end: 1.3),
        Token(text: " And", start: 2.4, end: 2.6), Token(text: " then", start: 2.6, end: 2.7),
    ]

    @Test func keepsTheWordsAfterTheCommittedOnes() {
        let commit = RollingPass.Commit(
            text: "We use it.", until: 2.0, boundary: 0.9, tail: ["use", "it"])
        let kept = RollingPass.keep(tokens, after: commit)
        #expect(kept.words == "And then")
        #expect(kept.punctuation == ".")
        #expect(kept.lastStart == 2.6)
        #expect(kept.keys == ["and", "then"])
    }

    @Test func aCommittedWordEmittedLaterInTheNextWindowIsNotKeptAgain() {
        // "the" was committed at 3.28; the next window emits it at 3.36, inside the pause.
        let window = [
            Token(text: " once", start: 2.1, end: 2.2), Token(text: ",", start: 3.12, end: 3.2),
            Token(text: " the", start: 3.36, end: 3.44),
            Token(text: " icon", start: 4.24, end: 4.4),
        ]
        let commit = RollingPass.Commit(
            text: "once, the", until: 3.56, boundary: 3.28, tail: ["once", "the"])
        #expect(RollingPass.keep(window, after: commit).words == "icon")
        // Heard differently, the seam falls back to time: a frame past the committed word.
        let other = RollingPass.Commit(
            text: "once, a", until: 3.56, boundary: 3.28, tail: ["once", "a"])
        #expect(RollingPass.keep(window, after: other).words == "icon")
        let early = RollingPass.Commit(text: "once,", until: 3.0, boundary: 2.1, tail: ["once"])
        #expect(RollingPass.keep(window, after: early).words == "the icon")
    }

    @Test func theMatchIsTheNearestToTheBoundary() {
        let window = [
            Token(text: " the", start: 1.0, end: 1.1), Token(text: " cat", start: 1.2, end: 1.3),
            Token(text: " the", start: 2.0, end: 2.1), Token(text: " dog", start: 2.2, end: 2.3),
        ]
        let commit = RollingPass.Commit(text: "the", until: 2.3, boundary: 2.05, tail: ["the"])
        #expect(RollingPass.keep(window, after: commit).words == "dog")
    }

    @Test func aContinuationTokenNeverStartsTheKeptWords() {
        let split = [
            Token(text: "ction", start: 1.2, end: 1.4), Token(text: " now", start: 1.9, end: 2.1),
        ]
        let kept = RollingPass.keep(
            split, after: RollingPass.Commit(until: 1.3, boundary: 1.0, tail: ["x"]))
        #expect(kept.words == "now")
        #expect(kept.punctuation == "")
    }

    @Test func aWindowWithNoContextLeavesThePunctuation() {
        let kept = RollingPass.keep(tokens, after: RollingPass.Commit())
        #expect(kept.words == "we use it. And then")
        #expect(kept.punctuation == nil)
    }

    @Test func joinKeepsPunctuationUnlessTheLaterWindowHasSome() {
        #expect(
            RollingPass.join("We use it.", punctuation: ",", "and then") == "We use it, and then")
        #expect(
            RollingPass.join("We use it.", punctuation: "", "and then") == "We use it. And then")
        #expect(RollingPass.join("We use it", punctuation: "", "and then") == "We use it and then")
        #expect(
            RollingPass.join("We use it.", punctuation: nil, "And then") == "We use it. And then")
        #expect(RollingPass.join("", punctuation: nil, "And then") == "And then")
        #expect(RollingPass.join("We use it.", punctuation: ".", "") == "We use it.")
    }

    @Test func commitCarriesTheLastThreeWords() {
        let kept = RollingPass.keep(tokens, after: RollingPass.Commit())
        let commit = RollingPass.commit(kept, after: RollingPass.Commit(), until: 3.0)
        #expect(commit.text == "we use it. And then")
        #expect(commit.until == 3.0)
        #expect(commit.boundary == 2.6)
        #expect(commit.tail == ["it", "and", "then"])
    }

    @Test func windowStartsAWindowBackOrAtTheContext() {
        #expect(
            abs(
                RollingPass.windowStart(
                    ending: 20, after: RollingPass.Commit(until: 18, boundary: 17.8)) - 5.04)
                < 0.001)
        #expect(
            abs(
                RollingPass.windowStart(
                    ending: 20, after: RollingPass.Commit(until: 3, boundary: 2.8)) - 0.8) < 0.001)
        #expect(RollingPass.windowStart(ending: 4, after: RollingPass.Commit()) == 0)
    }

    @Test func cutCommitsAtTheWidestGapBeforeTheMargin() throws {
        let commit = try #require(RollingPass.cut(tokens, ending: 4.0, after: RollingPass.Commit()))
        #expect(commit.text == "we use it.")
        #expect(commit.until == 1.3)
        #expect(commit.boundary == 0.9)
        #expect(commit.tail == ["we", "use", "it"])
        #expect(RollingPass.cut(tokens, ending: 4.0, after: commit) == nil)
    }

    @Test func theWindowIsOneEncoderRunExactly() {
        // 187 frames of 1280 samples: 640 samples more and the whole-take pass lays out a 2 s
        // fragment as a second window, which `WholeUnifiedEngine` refuses.
        #expect(RollingPass.windowSamples == 187 * 1280)
        #expect(RollingPass.window == 14.96)
        let layout = UnifiedBatchLayout(config: UnifiedConfig())
        #expect(layout.chunkStarts(totalSamples: RollingPass.windowSamples) == [0])
        #expect(layout.chunkStarts(totalSamples: RollingPass.windowSamples + 640).count == 2)
    }

    /// A word of letters only, as the seam finds words by their letters: 0 is "ba", 27 "bbb".
    private func name(_ index: Int) -> String {
        var letters = ""
        var rest = index
        repeat {
            letters.append(Character(UnicodeScalar(UInt8(97 + rest % 26))))
            rest /= 26
        } while rest > 0
        return "b" + letters
    }

    /// A take of `count` words, one every `every` seconds, each 0.3 s long, and a model that
    /// hears a word only when the window holds all of it.
    private func take(
        _ count: Int, every: Double = 0.5, pause: (at: Int, seconds: Double)? = nil
    ) -> [Token] {
        var start = 0.0
        return (0..<count).map { index in
            if let pause, index == pause.at { start += pause.seconds }
            defer { start += every }
            return Token(text: " " + name(index), start: start, end: start + 0.3)
        }
    }

    private func hear(
        _ words: [Token], total: Int, from start: Int = 0,
        after commit: RollingPass.Commit = .init()
    ) async throws -> (text: String, windows: [Range<Int>]) {
        var windows: [Range<Int>] = []
        let text = try await RollingPass.hear(from: start, to: total, after: commit) { range in
            windows.append(range)
            let from = Double(range.lowerBound) / 16_000
            let to = Double(range.upperBound) / 16_000
            return words.filter { $0.start >= from && $0.end <= to }
        }
        return (text, windows)
    }

    @Test func aTakeOfOneWindowIsHeardOnceAndWhole() async throws {
        let words = take(20)
        let heard = try await hear(words, total: 160_000)
        #expect(heard.windows == [0..<160_000])
        #expect(
            heard.text
                == words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        )
    }

    @Test func aWordAtTheVeryStartIsKept() async throws {
        let heard = try await hear([Token(text: " Okay", start: 0.0, end: 0.3)], total: 16_000)
        #expect(heard.text == "Okay")
    }

    @Test(arguments: [15.0, 15.04, 17.0, 39.6, 61.3])
    func everyWindowIsOneEncoderRunAndEveryWordIsHeardOnce(seconds: Double) async throws {
        let total = Int(seconds * 16_000)
        let words = take(Int(seconds / 0.5) - 1)
        let heard = try await hear(words, total: total)
        #expect(heard.windows.allSatisfy { $0.count <= RollingPass.windowSamples })
        #expect(heard.windows.last?.upperBound == total)
        // Every window but the first starts with context before the words it adds.
        #expect(
            heard.text
                == words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        )
    }

    @Test func aLongPauseLosesNoWord() async throws {
        // 10 s of words, 20 s of quiet, 10 s of words: the quiet holds no gap between words.
        let words = take(40, pause: (20, 20))
        let heard = try await hear(words, total: 40 * 16_000)
        #expect(heard.windows.allSatisfy { $0.count <= RollingPass.windowSamples })
        #expect(
            heard.text
                == words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        )
    }

    @Test func wordsWithNoGapAreCommittedWhole() async throws {
        // Words back to back, 0.3 s each with no gap: no cut, so a forced one.
        var start = 0.0
        let words = (0..<100).map { index in
            defer { start += 0.3 }
            return Token(text: " " + name(index), start: start, end: start + 0.3)
        }
        let heard = try await hear(words, total: 31 * 16_000)
        #expect(heard.windows.allSatisfy { $0.count <= RollingPass.windowSamples })
        #expect(
            heard.text
                == words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        )
    }

    @Test func aReleaseHearsOnFromTheCommit() async throws {
        let words = take(80)
        let commit = try #require(
            RollingPass.cut(words.filter { $0.end <= 12 }, ending: 14, after: RollingPass.Commit()))
        let start = RollingPass.windowStart(ending: 40, after: commit)
        let heard = try await hear(
            words, total: 40 * 16_000, from: Int(start * 16_000), after: commit)
        #expect(heard.windows.allSatisfy { $0.count <= RollingPass.windowSamples })
        #expect(
            heard.text
                == words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        )
    }
}
