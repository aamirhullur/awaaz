import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct ShapedTextTests {
    private let matcher = DictionaryMatcher(
        words: ["Aedne", "cmux", "T3 Code", "Claude Code", "CLAUDE.md"],
        replacements: [Replacement(spoken: "post grass", written: "Postgres")])
    private let shaper = Shaper(
        replacements: [
            Replacement(spoken: "post grass", written: "Postgres"),
            Replacement(spoken: "um", written: ""),
            Replacement(spoken: "aedne", written: "Aedne Health"),
            Replacement(spoken: "karan", written: "Karan"),
            Replacement(spoken: "dont", written: "don't"),
        ],
        snippets: [Snippet(trigger: "my email", text: "name@example.com")])

    @Test(
        "the text with provenance is the text the passes give",
        arguments: [
            "log into Edne and check",
            "um so post grass is up, um",
            "send it to my email please",
            "first line new line second line new paragraph third",
            "Hello there. this is wrong scratch that Right.",
            "scratch that",
            "ping karan, i dont know what see mux is",
            "So T3 code and claude code, then the Claude MD file",
            "caf\u{E9} \u{1F600} um emoji \u{1F1EE}\u{1F1F3} flags new line done",
            "",
            "   ",
            "um",
            "a um, b",
        ])
    func textMatches(transcript: String) {
        for mode in [TakeMode.dictate, .raw] {
            let shaped = shaper.shapedWithProvenance(transcript, mode: mode, dictionary: matcher)
            #expect(shaped.text == shaper.shape(matcher.correct(transcript), mode: mode))
            #expect(shaped.heard == transcript)
            expectWellFormed(shaped)
            let plain = shaper.shapedWithProvenance(transcript, mode: mode, dictionary: nil)
            #expect(plain.text == shaper.shape(transcript, mode: mode))
            expectWellFormed(plain)
        }
    }

    @Test func untouchedTextIsOneHeardSpan() {
        let shaped = shaper.shapedWithProvenance(
            "nothing to change", mode: .dictate, dictionary: nil)
        #expect(shaped.spans == [ShapedSpan(range: 0..<17, origin: .heard, heardRange: 0..<17)])
        #expect(shaped.heardRange(of: 8..<10) == 8..<10)
    }

    @Test func aMatcherWordIsOneSpanOverTheHeardWords() throws {
        let shaped = shaper.shapedWithProvenance(
            "log into Edne and check", mode: .raw, dictionary: matcher)
        #expect(shaped.text == "log into Aedne and check")
        let span = try #require(shaped.spans.first { $0.origin != .heard })
        #expect(span.origin == .matcher(term: "Aedne"))
        #expect(shaped.text(in: span.range) == "Aedne")
        #expect(shaped.heardText(in: span.heardRange) == "Edne")
        // The words around it went in as heard, at the same offsets less the one extra letter.
        #expect(shaped.heardRange(of: 0..<3) == 0..<3)
        #expect(shaped.heardRange(of: 15..<18) == 14..<17)
        #expect(shaped.heardRange(of: 9..<14) == nil)
    }

    @Test func aReplacementOverAMatcherWordStillPointsAtTheHeardWords() throws {
        let shaped = shaper.shapedWithProvenance(
            "call Edne today", mode: .dictate, dictionary: matcher)
        #expect(shaped.text == "call Aedne Health today")
        let span = try #require(shaped.spans.first { $0.origin != .heard })
        #expect(
            span.origin == .replacement(Replacement(spoken: "aedne", written: "Aedne Health")))
        #expect(shaped.text(in: span.range) == "Aedne Health")
        #expect(shaped.heardText(in: span.heardRange) == "Edne")
    }

    @Test func replacementsAndSnippetsAreTheirOwnSpans() {
        let shaped = shaper.shapedWithProvenance(
            "the post grass box, send to my email", mode: .dictate, dictionary: nil)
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
            "the post grass box", mode: .raw, dictionary: nil)
        #expect(shaped.text == "the post grass box")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
    }

    @Test func aRemovedWordLeavesHeardSpansThatSkipIt() {
        let shaped = shaper.shapedWithProvenance("so um yes", mode: .dictate, dictionary: nil)
        #expect(shaped.text == "so yes")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
        #expect(shaped.heardRange(of: 3..<6) == 6..<9)
        // Across the removed word the shaped text is not one stretch of the transcript.
        #expect(shaped.heardRange(of: 0..<6) == nil)
    }

    @Test func aLineBreakIsACommandSpanOverTheCommand() throws {
        let shaped = shaper.shapedWithProvenance(
            "first new paragraph Second", mode: .dictate, dictionary: nil)
        #expect(shaped.text == "first\n\nSecond")
        let span = try #require(shaped.spans.first { $0.origin == .command })
        #expect(shaped.text(in: span.range) == "\n\n")
        #expect(shaped.heardText(in: span.heardRange) == "new paragraph")
        #expect(shaped.heardRange(of: 7..<13) == 20..<26)
    }

    @Test func scratchedWordsLeaveNoSpan() {
        let shaped = shaper.shapedWithProvenance(
            "Keep this. Drop this scratch that Then more.", mode: .dictate, dictionary: nil)
        #expect(shaped.text == "Keep this. Then more.")
        #expect(shaped.spans.allSatisfy { $0.origin == .heard })
        #expect(shaped.heardText(in: shaped.heardRange(of: 11..<15) ?? 0..<0) == "Then")
    }

    @Test func offsetsCountUTF16() {
        let transcript = "\u{1F600} Edne"
        let shaped = shaper.shapedWithProvenance(transcript, mode: .raw, dictionary: matcher)
        #expect(shaped.text == "\u{1F600} Aedne")
        #expect(shaped.spans.last?.range == 3..<8)
        #expect(shaped.spans.last?.heardRange == 3..<7)
    }

    @Test func theDictionaryChangesAreTheRuleAndMatcherSpans() {
        let shaped = shaper.shapedWithProvenance(
            "um the post grass box in Edne, ask karan, see mux, to my email", mode: .dictate,
            dictionary: matcher)
        #expect(
            shaped.text == "the Postgres box in Aedne Health, ask Karan, cmux, to name@example.com"
        )
        #expect(
            shaped.dictionaryChanges == [
                DictionaryChange(
                    heard: "post grass", written: "Postgres", range: 4..<12,
                    origin: .replacement(Replacement(spoken: "post grass", written: "Postgres"))),
                DictionaryChange(
                    heard: "Edne", written: "Aedne Health", range: 20..<32,
                    origin: .replacement(
                        Replacement(spoken: "aedne", written: "Aedne Health"))),
                DictionaryChange(
                    heard: "karan", written: "Karan", range: 38..<43,
                    origin: .replacement(Replacement(spoken: "karan", written: "Karan"))),
                DictionaryChange(
                    heard: "see mux", written: "cmux", range: 45..<49,
                    origin: .matcher(term: "cmux")),
            ])
        // A rule that writes back the heard words exactly changed nothing.
        let same = shaper.shapedWithProvenance("ask Karan", mode: .dictate, dictionary: nil)
        #expect(same.dictionaryChanges.isEmpty)
    }

    @Test func codableRoundTrip() throws {
        let shaped = shaper.shapedWithProvenance(
            "the post grass box in Edne new line my email", mode: .dictate, dictionary: matcher)
        let data = try JSONEncoder().encode(shaped)
        #expect(try JSONDecoder().decode(ShapedText.self, from: data) == shaped)
    }

    /// The spans cover the text in order, each heard span's text is the transcript's text at its
    /// heard range, and every heard range lies inside the transcript.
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
