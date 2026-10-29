import Testing

@testable import AwaazWriting

@Suite struct SpokenCommandsTests {
    @Test(
        "commands apply left to right, whole phrases only",
        arguments: [
            // New paragraph and new line, with and without the transcriber's punctuation.
            ("Hello there. New paragraph. How are you?", "Hello there.\n\nHow are you?"),
            ("Hello there new paragraph How are you", "Hello there\n\nHow are you"),
            ("First line. New line. Second line.", "First line.\nSecond line."),
            ("First line newline Second line", "First line\nSecond line"),
            ("First line. Newline. Second line.", "First line.\nSecond line."),
            ("Dear Sam, new line, thanks for the notes.", "Dear Sam,\nthanks for the notes."),
            ("Hello. NEW PARAGRAPH. World", "Hello.\n\nWorld"),
            ("Hello new  paragraph World", "Hello\n\nWorld"),
            ("A. New line. New line. B.", "A.\n\nB."),
            ("Hello new paragraph", "Hello\n\n"),
            ("Hello new paragraph ", "Hello\n\n"),
            ("New paragraph. Hello", "\n\nHello"),
            ("Is that it... New line... Yes.", "Is that it...\nYes."),
            // Scratch that, back to the previous sentence end.
            (
                "I can come Monday. Actually Tuesday, scratch that. Wednesday works.",
                "I can come Monday. Wednesday works."
            ),
            (
                "I can come Monday. Actually Tuesday. Scratch that. Wednesday works.",
                "I can come Monday. Wednesday works."
            ),
            ("Call Sam. Send it today, scratch that,", "Call Sam."),
            ("Is it done? Not yet, scratch that! Yes.", "Is it done? Yes."),
            ("Monday. Tuesday scratch that Wednesday", "Monday. Wednesday"),
            ("Line one\nLine two scratch that", "Line one\n"),
            ("Hello. Scratch that", ""),
            ("Scratch that. Hello.", "Hello."),
            ("scratch that", ""),
            ("Wait scratch that, scratch that. Done.", "Done."),
            ("Really?! Scratch that. Fine.", "Fine."),
            // Scratch that right after a new paragraph takes the break and the sentence.
            ("One. Two. New paragraph. Scratch that. Three.", "One. Three."),
            ("One. New line. Scratch that. Two.", "Two."),
            // Inside a longer phrase, nothing happens.
            ("scratch that idea is good", "scratch that idea is good"),
            ("The scratch that remains", "The scratch that remains"),
            ("We need a new line of code", "We need a new line of code"),
            ("Start a new paragraph here", "Start a new paragraph here"),
            ("The newline character", "The newline character"),
            ("Renew line items. Newlines matter.", "Renew line items. Newlines matter."),
            ("Scratch that's fine", "Scratch that's fine"),
            ("a new line-based format", "a new line-based format"),
            ("", ""),
            ("Plain text with no commands.", "Plain text with no commands."),
        ])
    func applies(transcript: String, expected: String) {
        #expect(SpokenCommands.apply(transcript) == expected)
    }
}
