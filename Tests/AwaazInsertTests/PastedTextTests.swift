import AwaazCore
import Testing

@testable import AwaazInsert

@Suite struct PastedTextTests {
    @Test(
        "a take pastes with one space after it, unless it already ends in whitespace",
        arguments: [
            ("Hello there.", "Hello there. "),
            ("hello", "hello "),
            ("Hello there. ", "Hello there. "),
            ("First line\n", "First line\n"),
            ("tabbed\t", "tabbed\t"),
            ("", ""),
        ])
    func spaces(text: String, expected: String) {
        #expect(PastedText.of(text, mode: .dictate) == expected)
        #expect(PastedText.of(text, mode: .raw) == expected)
    }

    @Test("a rewrite replaces the selection exactly")
    func rewriteGetsNoSpace() {
        let rewrite = TakeMode.rewrite(selection: "words")
        #expect(PastedText.of("Better words.", mode: rewrite) == "Better words.")
        let around = CaretSurroundings(before: "a", after: "b")
        #expect(PastedText.of("Better words.", mode: rewrite, around: around) == "Better words.")
    }

    @Test(
        "a space goes in front when the caret sits right after a word or closing punctuation",
        arguments: [
            ("g", " tomorrow at five "),
            ("7", " tomorrow at five "),
            (".", " tomorrow at five "),
            (",", " tomorrow at five "),
            (")", " tomorrow at five "),
            (" ", "tomorrow at five "),
            ("\u{00A0}", "tomorrow at five "),
            ("\n", "tomorrow at five "),
            ("(", "tomorrow at five "),
            ("\"", "tomorrow at five "),
        ] as [(Character, String)])
    func leadingSpace(before: Character, expected: String) {
        let around = CaretSurroundings(before: before)
        #expect(PastedText.of("tomorrow at five", mode: .dictate, around: around) == expected)
    }

    @Test("nothing goes in front at the start of a field, or of text that brings its own break")
    func noLeadingSpace() {
        #expect(PastedText.of("hello", mode: .dictate, around: CaretSurroundings()) == "hello ")
        let afterWord = CaretSurroundings(before: "g")
        #expect(PastedText.of("\nhello", mode: .dictate, around: afterWord) == "\nhello ")
        #expect(PastedText.of(", and so on", mode: .dictate, around: afterWord) == ", and so on ")
    }

    // ADR 0008 D154
    @Test(
        "text that opens a line starts a new one unless the caret is at the start of one",
        arguments: [
            (nil, "1. Milk "), ("\n", "1. Milk "), ("g", "\n1. Milk "), (".", "\n1. Milk "),
            (" ", "\n1. Milk "),
        ] as [(Character?, String)])
    func opensALine(before: Character?, expected: String) {
        let around = CaretSurroundings(before: before)
        #expect(
            PastedText.of("1. Milk", mode: .dictate, around: around, opensLine: true) == expected)
    }

    @Test(
        "the space after is left out when a space or closing punctuation already follows",
        arguments: [
            (" ", "hello"),
            ("\u{00A0}", "hello"),
            (".", "hello"),
            (",", "hello"),
            (")", "hello"),
            ("w", "hello "),
            ("(", "hello "),
            ("\n", "hello "),
        ] as [(Character, String)])
    func trailingSpace(after: Character, expected: String) {
        let around = CaretSurroundings(after: after)
        #expect(PastedText.of("hello", mode: .dictate, around: around) == expected)
    }

    @Test("a take between a word and a comma gets a space in front and none after")
    func bothSides() {
        let around = CaretSurroundings(before: "s", after: ",")
        #expect(PastedText.of("and more", mode: .dictate, around: around) == " and more")
    }
}
