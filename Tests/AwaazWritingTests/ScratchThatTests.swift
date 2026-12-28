import Testing

@testable import AwaazWriting

// ADR 0008 D90
@Suite struct ScratchThatTests {
    @Test(
        "scratch that takes the whole sentence, whatever full stops it holds",
        arguments: [
            (
                "Send the notes. The price is 3.5 dollars. Scratch that. Call Sam.",
                "Send the notes. Call Sam."
            ),
            (
                "Send the notes. Write to sam@example.com today. Scratch that. Call Sam.",
                "Send the notes. Call Sam."
            ),
            ("Send the notes. Ask Dr. Smith. Scratch that. Call Sam.", "Send the notes. Call Sam."),
            (
                "Send the notes. Meet at 3 p.m. on Friday. Scratch that. Call Sam.",
                "Send the notes. Call Sam."
            ),
            (
                "Send the notes. Bring fruit, e.g. Fuji apples. Scratch that. Call Sam.",
                "Send the notes. Call Sam."
            ),
            ("The price is 3.5 dollars, scratch that. Call Sam.", "Call Sam."),
            (
                "She said \"go now.\" It was 2.5 miles. Scratch that. Call Sam.",
                "She said \"go now.\" Call Sam."
            ),
            (
                "Send the notes. She said \"go now.\" Scratch that. Call Sam.",
                "Send the notes. Call Sam."
            ),
            ("Line one\nVersion 2.0 is out. Scratch that. Call Sam.", "Line one\nCall Sam."),
        ])
    func aFullStopInsideASentenceDoesNotEndIt(transcript: String, expected: String) {
        #expect(SpokenCommands.apply(transcript) == expected)
    }

    @Test(
        "a sentence that ends still stops it",
        arguments: [
            ("Meet at 3 p.m. Then go home. Scratch that.", "Meet at 3 p.m."),
            ("Is it 3.5? No. Scratch that. Yes.", "Is it 3.5? Yes."),
            ("Say no. 3 people came. Scratch that.", "Say no."),
            ("Really?! It is. Scratch that. Fine.", "Really?! Fine."),
        ])
    func theSentenceBeforeStays(transcript: String, expected: String) {
        #expect(SpokenCommands.apply(transcript) == expected)
    }
}
