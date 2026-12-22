import AwaazCore

extension ShapedText {
    // ADR 0019 D18
    /// The stretches of the transcript the passes took out for good, as heard and in the order they were said: never a filler, nor words said again right after.
    package var lostWords: [String] {
        let atoms = SpokenCleanup.Atom.all(in: heard)
        let isOut = atoms.map { atom in
            atom.firstLetter.map { letter in removed.contains { $0.contains(letter) } } ?? false
        }
        var lost: [String] = []
        var start = 0
        while start < atoms.count {
            guard isOut[start] else {
                start += 1
                continue
            }
            var end = start
            while end < atoms.count, isOut[end] || atoms[end].key.isEmpty { end += 1 }
            let run = atoms[start..<end].filter { !$0.key.isEmpty && !$0.isFiller }
            let after = (end..<atoms.count).filter { !isOut[$0] }.map { atoms[$0].key }
            if let first = run.first, let last = run.last,
                !Self.comesAgain(run.map(\.key), in: after.filter { !$0.isEmpty })
            {
                lost.append(heardText(in: first.range.lowerBound..<last.range.upperBound))
            }
            start = end
        }
        return lost
    }

    private static func comesAgain(_ run: [String], in after: [String]) -> Bool {
        (1...run.count).contains { size in
            run.prefix(size) == after.prefix(size)
                && run.indices.allSatisfy { run[$0] == run[$0 % size] }
                && run.count.isMultiple(of: size)
        }
    }
}

extension SpokenCleanup.Atom {
    fileprivate var isFiller: Bool {
        SaidWords.fillers.contains(key) && !isAllCaps
    }

    fileprivate var firstLetter: Int? {
        var offset = range.lowerBound
        for character in text {
            if character.isLetter || character.isNumber { return offset }
            offset += character.utf16.count
        }
        return nil
    }
}
