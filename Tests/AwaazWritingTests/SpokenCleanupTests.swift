import AwaazCore
import Testing

@testable import AwaazWriting

// ADR 0008 D143
@Suite struct SpokenCleanupTests {
    private let shaper = Shaper(replacements: [], snippets: [])

    static let measured: [(String, String)] = [
        ("Stop now. Stop now.", "Stop now. Stop now."),
        ("no parking no parking", "no parking no parking"),
        ("do not do not", "do not do not"),
        ("one one five", "one one five"),
        ("very good very good", "very good very good"),
        ("Go to the ER", "Go to the ER"),
        ("Uh, the plan is set.", "The plan is set."),
        ("Ah, I see.", "I see."),
        ("we went um to the store", "we went to the store"),
        ("It was fine. Uh, then we left.", "It was fine. Then we left."),
        ("we left uh.", "we left."),
        ("buy UH before close", "buy UH before close"),
        ("the ER doctor said um wait", "the ER doctor said wait"),
        ("ask Er about it", "ask Er about it"),
        ("no no no", "no no no"),
        ("I said that that is fine", "I said that that is fine"),
        ("she had had enough", "she had had enough"),
        ("it was very very good", "it was very very good"),
        ("bye bye", "bye bye"),
        ("really good really good", "really good really good"),
        ("I I think so", "I think so"),
        ("the the cat", "the cat"),
        ("we we went home", "we went home"),
        ("The the cat sat.", "The cat sat."),
        ("I think I think we should go", "I think we should go"),
        ("the uh the plan", "the plan"),
        ("the the the plan", "the plan"),
        ("go to the um to the store", "go to the store"),
        ("Um, the the ER is busy.", "The ER is busy."),
        ("I, I think so", "I think so"),
        ("five five five one two", "five five five one two"),
        ("room one one", "room one one"),
        ("call 555 555 1234", "call 555 555 1234"),
        ("oh oh seven", "oh oh seven"),
        ("a thousand thousand times", "a thousand thousand times"),
        ("Velda Velda Quorn", "Velda Velda Quorn"),
        ("I met Velda Velda Quorn", "I met Velda Velda Quorn"),
        ("ask Sam Sam", "ask Sam Sam"),
        ("the UH UH shares", "the UH UH shares"),
        ("the ER ER wing", "the ER ER wing"),
        ("It was good. Good.", "It was good. Good."),
        ("I said go. go now", "I said go. go now"),
        ("we never never left", "we never never left"),
        ("I don't don't know", "I don't don't know"),
    ]

    @Test("dictate mode gives the output the measured rules give", arguments: measured)
    func matchesTheMeasuredRules(heard: String, expected: String) {
        #expect(
            shaper.shapedWithProvenance(heard, mode: .dictate, dictionary: nil).text == expected)
    }

    @Test(
        "raw mode, a rewrite and a meeting line keep every word",
        arguments: ["um the the plan", "Uh, I I think so.", "we left uh."])
    func otherPathsAreUntouched(heard: String) {
        for mode in [TakeMode.raw, .rewrite(selection: "the old text")] {
            let shaped = shaper.shapedWithProvenance(heard, mode: mode, dictionary: nil)
            #expect(shaped.text == heard)
            #expect(shaped.removed.isEmpty)
        }
        let line = shaper.shapedLine(heard, dictionary: nil)
        #expect(line.text == heard)
        #expect(line.removed.isEmpty)
    }

    @Test(
        "dictate mode only removes heard words and keeps the rest in order",
        arguments: measured.map(\.0))
    func onlyRemovesWords(heard: String) {
        let words = { (text: String) in
            text.lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
                .map(String.init)
        }
        let kept = words(shaper.shapedWithProvenance(heard, mode: .dictate, dictionary: nil).text)
        var remaining = words(heard)[...]
        for word in kept {
            guard let index = remaining.firstIndex(of: word) else {
                Issue.record("\(word) is not a heard word in order")
                return
            }
            remaining = remaining[remaining.index(after: index)...]
        }
    }

    @Test func eachRemovedWordIsRecorded() {
        let heard = "Uh, the the plan is set."
        let shaped = shaper.shapedWithProvenance(heard, mode: .dictate, dictionary: nil)
        #expect(shaped.text == "The plan is set.")
        #expect(shaped.removed == [0..<3, 4..<7])
        #expect(shaped.removed.map { shaped.heardText(in: $0) } == ["Uh,", "the"])
        #expect(
            shaped.spans == [
                ShapedSpan(range: 0..<3, origin: .cleanup, heardRange: 8..<11),
                ShapedSpan(range: 3..<16, origin: .heard, heardRange: 11..<24),
            ])
    }

    @Test func aMovedEndMarkIsStillHeard() {
        let shaped = shaper.shapedWithProvenance("we left uh.", mode: .dictate, dictionary: nil)
        #expect(shaped.text == "we left.")
        #expect(shaped.removed == [8..<11])
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
        #expect(shaped.heardRange(of: 7..<8) == 10..<11)
    }

    @Test func removalsOutliveTheLaterPasses() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: "plan", written: "roadmap")], snippets: [])
        let shaped = shaper.shapedWithProvenance(
            "the the plan new line um Done", mode: .dictate,
            dictionary: DictionaryMatcher(words: ["Quorvel"]))
        #expect(shaped.text == "the roadmap\nDone")
        #expect(shaped.removed.map { shaped.heardText(in: $0) } == ["the", "um"])
    }

    @Test func aLineBreakBeforeARemovedWordStays() {
        let shaped = shaper.shapedWithProvenance(
            "That is done.\nUm, next one", mode: .dictate, dictionary: nil)
        #expect(shaped.text == "That is done.\nNext one")
    }

    @Test(
        "a spoken command said twice is never taken for a stutter",
        arguments: [
            "first point new line new line second point", "one newline newline two",
            "intro new paragraph new paragraph body", "keep this scratch that scratch that",
        ])
    func repeatedCommandsStay(heard: String) {
        #expect(
            shaper.shapedWithProvenance(heard, mode: .dictate, dictionary: nil).text
                == shaper.shape(heard, mode: .raw))
    }

    @Test func untouchedTextIsTheSameValue() {
        let heard = "nothing to clean here"
        #expect(
            shaper.shapedWithProvenance(heard, mode: .dictate, dictionary: nil)
                == ShapedText(heard: heard))
    }
}
