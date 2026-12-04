import Testing

@testable import AwaazCommand

@Suite struct PrintableTests {
    @Test func aTerminalNeverGetsAControlSequenceFromMeetingText() {
        let text = "# Call\u{1B}]0;owned\u{07}\n\n**Eve\u{9B}31m** (0:01): hi\u{202E}there\tok\r\n"
        #expect(
            Answer.printable(text, keepingLines: true)
                == "# Call\u{FFFD}]0;owned\u{FFFD}\n\n**Eve\u{FFFD}31m** (0:01): hi\u{FFFD}there\tok\u{FFFD}\n"
        )
        #expect(Answer.printable("a\nb\u{1B}c", keepingLines: false) == "a b\u{FFFD}c")
    }

    @Test func emojiAndOtherScriptsPassUntouched() {
        let text =
            "Priya \u{1F469}\u{200D}\u{1F4BB} \u{0928}\u{092E}\u{0938}\u{094D}\u{0924}\u{0947}\n"
        #expect(Answer.printable(text, keepingLines: true) == text)
    }
}
