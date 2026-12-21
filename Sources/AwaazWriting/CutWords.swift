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
    package func cutting(words: Set<Int>) -> ShapedText {
        SpokenCleanup.cutting(self, words: words)
    }
}
