import AwaazCore
import Testing

@testable import AwaazWriting

@Suite struct ShaperTests {
    private let shaper = Shaper(
        replacements: [
            Replacement(spoken: "see vix", written: "cvix"),
            Replacement(spoken: "ah waz", written: "Awaaz"),
            Replacement(spoken: "tide field", written: "Tidefield"),
            Replacement(spoken: "hertz", written: "hertz"),
            Replacement(spoken: "karan", written: "Karan"),
            Replacement(spoken: "new york", written: "New York"),
            Replacement(spoken: "new york times", written: "NYT"),
            Replacement(spoken: "field", written: "Field"),
            Replacement(spoken: "dont", written: "don't"),
            Replacement(spoken: "t", written: "X"),
            Replacement(spoken: "um", written: ""),
            Replacement(spoken: "eleven thirty", written: "11:30"),
            Replacement(spoken: "foo", written: "foo bar"),
            Replacement(spoken: "bar", written: "baz"),
            Replacement(spoken: "e-mail", written: "email"),
            Replacement(spoken: "ML", written: "Emil"),
            Replacement(spoken: "aton", written: "aevon"),
        ],
        snippets: [
            Snippet(trigger: "my email", text: "name@example.com"),
            Snippet(trigger: "my address", text: "1 Main St\nSpringfield"),
            Snippet(trigger: "sign off", text: "Best,\nSam"),
        ]
    )

    @Test(
        "replacements and snippets apply whole-word, case-insensitively, longest first",
        arguments: [
            (
                "ping karan about the see vix pane and the ah waz build, also check tide field on "
                    + "hertz before the demo, it's at eleven thirty",
                "ping Karan about the cvix pane and the Awaaz build, also check Tidefield on "
                    + "hertz before the demo, it's at 11:30"
            ),
            ("Hertz is up", "Hertz is up"),
            ("HERTZ IS UP", "HERTZ IS UP"),
            ("See vix is open", "Cvix is open"),
            ("SEE VIX is open", "CVIX is open"),
            ("TIDE FIELD is down", "Tidefield is down"),
            ("KARAN called", "Karan called"),
            ("hertzes and thertz and hertz2 stay", "hertzes and thertz and hertz2 stay"),
            ("open see  vix now", "open cvix now"),
            ("see, vix", "see, vix"),
            ("check hertz, then (see vix).", "check hertz, then (cvix)."),
            ("hertz?", "hertz?"),
            ("read the new york times today", "read the NYT today"),
            ("fly to new york", "fly to New York"),
            ("tide field up", "Tidefield up"),
            ("send it to my email please", "send it to name@example.com please"),
            ("My Email is below", "name@example.com is below"),
            ("ship to my address.", "ship to 1 Main St\nSpringfield."),
            ("foo", "foo bar"),
            ("i dont know", "i don't know"),
            ("don't touch it", "don't touch it"),
            ("'t' and t", "'X' and X"),
            ("um so hertz", "so hertz"),
            ("so um hertz", "so hertz"),
            ("so um.", "so."),
            ("um", ""),
            ("Um, so", ", so"),
            ("Eleven thirty sharp", "11:30 sharp"),
            ("send an e-mail and an e - mail", "send an email and an email"),
            ("  hertz\n", "  hertz\n"),
            ("use ML's design skills", "use Emil's design skills"),
            ("use ml's skills and ML", "use Emil's skills and Emil"),
            ("ATON'S build and Aton's", "AEVON'S build and Aevon's"),
            ("um's and karan'll stay", "um's and karan'll stay"),
            ("hertz's", "hertz's"),
            ("", ""),
            ("nothing to do here", "nothing to do here"),
        ])
    func shapes(transcript: String, expected: String) {
        #expect(shaper.expand(transcript) == expected)
    }

    @Test("a shaper without rules returns the transcript untouched")
    func noRules() {
        let shaper = Shaper(replacements: [], snippets: [])
        #expect(shaper.expand("um, hertz?") == "um, hertz?")
    }

    @Test("a replacement beats a snippet with the same trigger")
    func replacementBeatsSnippet() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: "ping", written: "PING")],
            snippets: [Snippet(trigger: "ping", text: "expanded")])
        #expect(shaper.expand("ping") == "PING")
    }

    @Test("a longer snippet beats a shorter replacement")
    func longerSnippetWins() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: "ping", written: "PING")],
            snippets: [Snippet(trigger: "ping me", text: "expanded")])
        #expect(shaper.expand("ping me later") == "expanded later")
        #expect(shaper.expand("ping later") == "PING later")
    }

    @Test("triggers without any word are ignored")
    func wordlessTriggers() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: " ... ", written: "x")],
            snippets: [Snippet(trigger: "", text: "y")])
        #expect(shaper.expand("keep ... this") == "keep ... this")
    }

    @Test("triggers match in the middle of longer punctuation runs")
    func punctuationRuns() {
        #expect(shaper.expand("\"hertz\" -- see vix!!") == "\"hertz\" -- cvix!!")
    }

    @Test(
        "commands apply in every mode, replacements and snippets only outside raw",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func modeSplit(mode: TakeMode) {
        let transcript = "ping karan about see vix. New paragraph. My email, scratch that. Done."
        let shaped = shaper.shape(transcript, mode: mode)
        if mode == .raw {
            #expect(shaped == "ping karan about see vix.\n\nDone.")
        } else {
            #expect(shaped == "ping Karan about cvix.\n\nDone.")
        }
    }

    @Test("commands run before replacements, so a replacement never forms a command")
    func commandsFirst() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: "scrap", written: "scratch that")], snippets: [])
        #expect(shaper.shape("Keep this. Scrap", mode: .dictate) == "Keep this. Scratch that")
        #expect(shaper.shape("Keep this. Scrap", mode: .raw) == "Keep this. Scrap")
    }

    @Test("a replacement cannot undo a scratched sentence")
    func scratchedTextIsGone() {
        #expect(shaper.shape("hertz is down, scratch that. Karan", mode: .dictate) == "Karan")
    }

    @Test(
        "a meeting line keeps spoken commands as the words that were said",
        arguments: [
            "Keep this. Scratch that. Done.",
            "hertz is down, scratch that. Karan",
            "First point. New paragraph. Second point.",
            "Item one new line Item two",
        ])
    func meetingLineKeepsCommands(transcript: String) {
        #expect(shaper.shape(transcript, mode: .raw) != transcript)
        #expect(shaper.shapedLine(transcript, dictionary: nil).text == transcript)
    }

    @Test("a meeting line applies replacements and the dictionary, and never a snippet")
    func meetingLineRules() {
        let line = shaper.shapedLine(
            "ask karan about see vix, then send my email to natan",
            dictionary: DictionaryMatcher(words: ["Natan"]))
        #expect(line.text == "ask Karan about cvix, then send my email to Natan")
        #expect(line.heard == "ask karan about see vix, then send my email to natan")
        #expect(
            line.spans.map(\.origin).filter { $0 != .heard } == [
                .replacement(Replacement(spoken: "karan", written: "Karan")),
                .replacement(Replacement(spoken: "see vix", written: "cvix")),
                .matcher(term: "Natan"),
            ])
    }

    @Test("a meeting line turns a name heard as letters into the dictionary word")
    func meetingLineLetters() {
        let line = shaper.shapedLine(
            "MDA said the build is green", dictionary: DictionaryMatcher(words: ["Emdia"]))
        #expect(line.text == "Emdia said the build is green")
        #expect(line.spans.map(\.origin).contains(.matcher(term: "Emdia")))
    }

    @Test(
        "letters a snippet's trigger uses go to the snippet, not to a name they spell",
        arguments: [
            ("open MDA now", "open Monthly Data Audit now"),
            ("open M D A now", "open M D A now"),
            ("open M.D.A. now", "open M.D.A. now"),
        ])
    func snippetHoldsItsLetters(text: String, expected: String) {
        let snippet = Snippet(trigger: "MDA", text: "Monthly Data Audit")
        let matcher = DictionaryMatcher(
            words: ["Emdia"], replacements: [], holding: [snippet.trigger])
        let shaper = Shaper(replacements: [], snippets: [snippet])
        #expect(matcher.correct(text) == text)
        #expect(
            shaper.shapedWithProvenance(text, mode: .dictate, dictionary: matcher).text
                == expected)
    }

    @Test(
        "letters a replacement listens for go to the replacement, not to a name they spell",
        arguments: [
            ("the MDA for iron", "the MINIMUM DAILY AMOUNT for iron"),
            ("the M D A for iron", "the M D A for iron"),
            ("the M.D.A. for iron", "the M.D.A. for iron"),
        ])
    func replacementHoldsItsLetters(text: String, expected: String) {
        let replacement = Replacement(spoken: "MDA", written: "minimum daily amount")
        let matcher = DictionaryMatcher(words: ["Emdia"], replacements: [replacement])
        let shaper = Shaper(replacements: [replacement], snippets: [])
        #expect(matcher.correct(text) == text)
        #expect(
            shaper.shapedWithProvenance(text, mode: .dictate, dictionary: matcher).text
                == expected)
        #expect(shaper.shapedLine(text, dictionary: matcher).text == expected)
    }

    @Test("a longer snippet never takes a meeting line from a replacement")
    func meetingLineSkipsLongerSnippets() {
        let shaper = Shaper(
            replacements: [Replacement(spoken: "ping", written: "PING")],
            snippets: [Snippet(trigger: "ping me", text: "expanded")])
        #expect(shaper.shapedLine("ping me later", dictionary: nil).text == "PING me later")
    }

    @Test("a shaper with only snippets leaves a meeting line as heard")
    func meetingLineWithOnlySnippets() {
        let shaper = Shaper(replacements: [], snippets: [Snippet(trigger: "my email", text: "x")])
        let line = shaper.shapedLine("send my email", dictionary: nil)
        #expect(line == ShapedText(heard: "send my email"))
    }
}
