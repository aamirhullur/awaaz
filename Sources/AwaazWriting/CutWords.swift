import AwaazCore

// ADR 0019 D6
/// The words of a take's text as the cut tagger reads them, and the runs of them it may cut.
package struct CutWords: Sendable, Equatable {
    /// Every word of the text, split at whitespace as the spoken cleanup splits it.
    package let words: [String]
    /// The runs of word indices that no spoken command spells or takes out, in order.
    package let segments: [Range<Int>]
    /// Whether each word ends a sentence.
    package let endsSentence: [Bool]

    package init(_ text: String) {
        let atoms = SpokenCleanup.Atom.all(in: text)
        let untouched = SpokenCommands.untouchedOffsets(in: text)
        words = atoms.map { String($0.text) }
        endsSentence = atoms.map(\.endsSentence)
        var segments: [Range<Int>] = []
        var start: Int?
        for (index, atom) in atoms.enumerated() {
            if Self.survives(atom, untouched) {
                start = start ?? index
            } else if let open = start {
                segments.append(open..<index)
                start = nil
            }
        }
        if let open = start { segments.append(open..<atoms.count) }
        self.segments = segments
    }

    private static func survives(_ atom: SpokenCleanup.Atom, _ untouched: Set<Int>) -> Bool {
        var offset = atom.range.lowerBound
        for character in atom.text {
            guard untouched.contains(offset) else { return false }
            offset += character.utf16.count
        }
        return true
    }
}

extension ShapedText {
    // ADR 0019 D7
    /// This text without the words at `words`, counted as `CutWords` counts them, with its spacing, sentence marks and provenance kept as the spoken cleanup keeps them.
    package func cutting(words: Set<Int>) -> ShapedText {
        SpokenCleanup.cutting(self, words: words)
    }
}
