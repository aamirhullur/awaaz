import AwaazCore

// ADR 0019 D6
package struct CutWords: Sendable, Equatable {
    package let words: [String]
    package let segments: [Range<Int>]
    package let endsSentence: [Bool]

    package init(_ text: String) {
        let atoms = SpokenCleanup.Atom.all(in: text)
        let untouched = SpokenCommands.untouchedOffsets(in: text)
        words = atoms.map { String($0.text) }
        endsSentence = atoms.map(\.endsSentence)
        segments = Array(
            atoms.indices(where: { atom in
                atom.text.indices.allSatisfy { untouched.contains($0.utf16Offset(in: text)) }
            }).ranges)
    }
}

extension ShapedText {
    // ADR 0019 D7
    package func cutting(words: Set<Int>) -> ShapedText {
        SpokenCleanup.cutting(self, words: words)
    }
}
