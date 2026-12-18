import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct ShapedTextTests {
    private let matcher = DictionaryMatcher(
        words: ["Aetme", "cvix", "Q7 Desk", "Claude Code", "FLAYT.md", "Arvia"],
        replacements: [Replacement(spoken: "post grass", written: "Postgres")])
    private static let replacements = [
        Replacement(spoken: "post grass", written: "Postgres"),
        Replacement(spoken: "um", written: ""),
        Replacement(spoken: "aetme", written: "Aetme Health"),
        Replacement(spoken: "zovek", written: "Zovek"),
        Replacement(spoken: "dont", written: "don't"),
    ]
    private let shaper = Shaper(
        replacements: replacements,
        snippets: [Snippet(trigger: "my email", text: "name@example.com")])

    private static let transcripts = [
        "log into Etme and check",
        "um so post grass is up, um",
        "send it to my email please",
        "first line new line second line new paragraph third",
        "Hello there. this is wrong scratch that Right.",
        "scratch that",
        "ping zovek, i dont know what see vix is",
        "So Q7 desk and claude code, then the Flayt MD file",
        "ask R.V.A. about it, then RVA's notes um",
        "caf\u{E9} \u{1F600} um emoji \u{1F1EE}\u{1F1F3} flags new line done",
        "",
        "   ",
        "um",
        "a um, b",
    ]

    @Test("the text with provenance is the text the passes give", arguments: transcripts)
    func textMatches(transcript: String) {
        for mode in [TakeMode.dictate, .raw] {
            let heard =
                mode == .dictate
                ? SpokenCleanup.apply(ShapedText(heard: transcript)).text : transcript
            let shaped = shaper.shapedWithProvenance(
                transcript, mode: mode, locale: Locales.english, dictionary: matcher)
            #expect(shaped.text == shaper.shape(matcher.correct(heard), mode: mode))
            #expect(shaped.heard == transcript)
            expectWellFormed(shaped)
            let plain = shaper.shapedWithProvenance(
                transcript, mode: mode, locale: Locales.english, dictionary: nil)
            #expect(plain.text == shaper.shape(heard, mode: mode))
            expectWellFormed(plain)
        }
    }

    @Test("a meeting line is the dictionary's words then the replacements", arguments: transcripts)
    func meetingLineMatches(transcript: String) {
        let replacing = Shaper(replacements: Self.replacements, snippets: [])
        for dictionary in [matcher, nil] {
            let line = shaper.shapedLine(transcript, dictionary: dictionary)
            #expect(line.text == replacing.expand(dictionary?.correct(transcript) ?? transcript))
            #expect(line.heard == transcript)
            #expect(line.spans.allSatisfy { $0.origin != .command })
            expectWellFormed(line)
        }
    }

    @Test func untouchedTextIsOneHeardSpan() {
        let shaped = shaper.shapedWithProvenance(
            "nothing to change", mode: .dictate, locale: Locales.english, dictionary: nil)
        #expect(shaped.spans == [ShapedSpan(range: 0..<17, origin: .heard, heardRange: 0..<17)])
        #expect(shaped.heardRange(of: 8..<10) == 8..<10)
    }

    @Test func aMatcherWordIsOneSpanOverTheHeardWords() throws {
        let shaped = shaper.shapedWithProvenance(
            "log into Etme and check", mode: .raw, locale: Locales.english, dictionary: matcher)
        #expect(shaped.text == "log into Aetme and check")
        let span = try #require(shaped.spans.first { $0.origin != .heard })
        #expect(span.origin == .matcher(term: "Aetme"))
        #expect(shaped.text(in: span.range) == "Aetme")
        #expect(shaped.heardText(in: span.heardRange) == "Etme")
        #expect(shaped.heardRange(of: 0..<3) == 0..<3)
        #expect(shaped.heardRange(of: 15..<18) == 14..<17)
        #expect(shaped.heardRange(of: 9..<14) == nil)
    }

    @Test func aReplacementOverAMatcherWordStillPointsAtTheHeardWords() throws {
        let shaped = shaper.shapedWithProvenance(
            "call Etme today", mode: .dictate, locale: Locales.english, dictionary: matcher)
        #expect(shaped.text == "call Aetme Health today")
        let span = try #require(shaped.spans.first { $0.origin != .heard })
        #expect(
            span.origin == .replacement(Replacement(spoken: "aetme", written: "Aetme Health")))
        #expect(shaped.text(in: span.range) == "Aetme Health")
        #expect(shaped.heardText(in: span.heardRange) == "Etme")
    }

    @Test func replacementsAndSnippetsAreTheirOwnSpans() {
        let shaped = shaper.shapedWithProvenance(
            "the post grass box, send to my email", mode: .dictate, locale: Locales.english,
            dictionary: nil)
        #expect(shaped.text == "the Postgres box, send to name@example.com")
        let written = shaped.spans.filter { $0.origin != .heard }
        #expect(
            written.map(\.origin) == [
                .replacement(Replacement(spoken: "post grass", written: "Postgres")),
                .snippet(Snippet(trigger: "my email", text: "name@example.com")),
            ])
        #expect(written.map { shaped.heardText(in: $0.heardRange) } == ["post grass", "my email"])
    }

    @Test func rawModeHasNoRuleSpans() {
        let shaped = shaper.shapedWithProvenance(
            "the post grass box", mode: .raw, locale: Locales.english, dictionary: nil)
        #expect(shaped.text == "the post grass box")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
    }

    @Test func aRemovedWordLeavesHeardSpansThatSkipIt() {
        let shaped = shaper.shapedWithProvenance(
            "so um yes", mode: .dictate, locale: Locales.english, dictionary: nil)
        #expect(shaped.text == "so yes")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
        #expect(shaped.heardRange(of: 3..<6) == 6..<9)
        #expect(shaped.heardRange(of: 0..<6) == nil)
    }

    @Test func aLineBreakIsACommandSpanOverTheCommand() throws {
        let shaped = shaper.shapedWithProvenance(
            "first new paragraph Second", mode: .dictate, locale: Locales.english, dictionary: nil)
        #expect(shaped.text == "first\n\nSecond")
        let span = try #require(shaped.spans.first { $0.origin == .command })
        #expect(shaped.text(in: span.range) == "\n\n")
        #expect(shaped.heardText(in: span.heardRange) == "new paragraph")
        #expect(shaped.heardRange(of: 7..<13) == 20..<26)
    }

    @Test func scratchedWordsLeaveNoSpan() {
        let shaped = shaper.shapedWithProvenance(
            "Keep this. Drop this scratch that Then more.", mode: .dictate, locale: Locales.english,
            dictionary: nil)
        #expect(shaped.text == "Keep this. Then more.")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
        #expect(shaped.heardText(in: shaped.heardRange(of: 11..<15) ?? 0..<0) == "Then")
    }

    @Test func offsetsCountUTF16() {
        let transcript = "\u{1F600} Etme"
        let shaped = shaper.shapedWithProvenance(
            transcript, mode: .raw, locale: Locales.english, dictionary: matcher)
        #expect(shaped.text == "\u{1F600} Aetme")
        #expect(shaped.spans.last?.range == 3..<8)
        #expect(shaped.spans.last?.heardRange == 3..<7)
    }

    @Test func theDictionaryChangesAreTheRuleAndMatcherSpans() {
        let shaped = shaper.shapedWithProvenance(
            "um the post grass box in Etme, ask zovek, see vix, to my email", mode: .dictate,
            locale: Locales.english,
            dictionary: matcher)
        #expect(
            shaped.text == "the Postgres box in Aetme Health, ask Zovek, cvix, to name@example.com"
        )
        #expect(
            shaped.dictionaryChanges == [
                DictionaryChange(
                    heard: "post grass", written: "Postgres", range: 4..<12,
                    origin: .replacement(Replacement(spoken: "post grass", written: "Postgres"))),
                DictionaryChange(
                    heard: "Etme", written: "Aetme Health", range: 20..<32,
                    origin: .replacement(
                        Replacement(spoken: "aetme", written: "Aetme Health"))),
                DictionaryChange(
                    heard: "zovek", written: "Zovek", range: 38..<43,
                    origin: .replacement(Replacement(spoken: "zovek", written: "Zovek"))),
                DictionaryChange(
                    heard: "see vix", written: "cvix", range: 45..<49,
                    origin: .matcher(term: "cvix")),
            ])
        let same = shaper.shapedWithProvenance(
            "ask Zovek", mode: .dictate, locale: Locales.english, dictionary: nil)
        #expect(same.dictionaryChanges.isEmpty)
    }

    @Test func codableRoundTrip() throws {
        let shaped = shaper.shapedWithProvenance(
            "the post grass box in Etme new line my email", mode: .dictate, locale: Locales.english,
            dictionary: matcher)
        let data = try JSONEncoder().encode(shaped)
        #expect(try JSONDecoder().decode(ShapedText.self, from: data) == shaped)
    }

    private func expectWellFormed(_ shaped: ShapedText) {
        var offset = 0
        for span in shaped.spans {
            #expect(span.range.lowerBound == offset)
            #expect(!span.range.isEmpty)
            #expect(span.heardRange.upperBound <= shaped.heard.utf16.count)
            if span.origin == .heard {
                #expect(shaped.text(in: span.range) == shaped.heardText(in: span.heardRange))
            }
            offset = span.range.upperBound
        }
        #expect(offset == shaped.text.utf16.count)
    }
}
