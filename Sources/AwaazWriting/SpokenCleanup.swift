import AwaazCore
import Foundation

// ADR 0008 D142
enum SpokenCleanup {
    static let fillers: Set<String> = ["um", "uh", "er", "erm", "ah", "uhm", "umm", "uhh"]

    // ADR 0008 D144
    static let meantRepeats: Set<String> = [
        "very", "really", "much", "more", "had", "bye", "ha", "far", "long", "again", "many", "way",
        "too", "over", "round", "around", "on", "knock", "tick", "hear", "well", "no", "yes",
        "yeah", "okay", "ok", "right", "that", "so", "go", "come", "hey", "her", "do", "now",
        "please", "blah", "hip", "chop", "yada", "ho",
    ]

    static let spelledNumbers: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
        "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "million", "billion", "oh",
    ]

    // ADR 0008 D145
    static let negations: Set<String> = [
        "no", "not", "never", "nothing", "nobody", "none", "nor", "neither", "without", "cannot",
        "dont", "doesnt", "didnt", "isnt", "arent", "wasnt", "werent", "wont", "cant", "couldnt",
        "shouldnt", "wouldnt", "havent", "hasnt", "hadnt", "aint", "mustnt", "neednt",
    ]

    // ADR 0008 D143
    static func applies(to locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    static func apply(_ text: ShapedText) -> ShapedText {
        let atoms = Atom.all(in: text.text)
        return cutting(text, atoms, repeatCuts(atoms, after: fillerCuts(atoms)))
    }

    // ADR 0019 D7
    static func cutting(_ text: ShapedText, words: Set<Int>) -> ShapedText {
        let atoms = Atom.all(in: text.text)
        return cutting(text, atoms, atoms.indices.map(words.contains))
    }

    private static func cutting(_ text: ShapedText, _ atoms: [Atom], _ cut: [Bool]) -> ShapedText {
        guard cut.contains(true) else { return text }
        let (shaped, dropped) = pieces(atoms, cut, in: text.text)
        let removed = (atoms.indices.filter { cut[$0] }.map { atoms[$0].range } + dropped)
            .sorted { $0.lowerBound < $1.lowerBound }
        return text.passed(through: shaped, removing: removed)
    }

    // ADR 0008 D143
    static func fillerCuts(_ atoms: [Atom]) -> [Bool] {
        atoms.indices.map { index in
            let atom = atoms[index]
            guard fillers.contains(atom.key), !atom.isAllCaps else { return false }
            return atom.isCapitalized ? opensSentence(atoms, index) : true
        }
    }

    // ADR 0008 D144
    static func repeatCuts(_ atoms: [Atom], after cut: [Bool]) -> [Bool] {
        let live = atoms.indices.filter { !atoms[$0].key.isEmpty && !cut[$0] }
        var cuts = cut
        var position = 0
        while position < live.count {
            var step = 1
            for size in [2, 1] where position + 2 * size <= live.count {
                let first = Array(live[position..<(position + size)])
                let second = Array(live[(position + size)..<(position + 2 * size)])
                guard first.map({ atoms[$0].key }) == second.map({ atoms[$0].key }) else {
                    continue
                }
                let between = (first[first.count - 1] + 1)..<second[0]
                if first.contains(where: { meantRepeats.contains(atoms[$0].key) })
                    || SpokenCommands.phrases.contains(first.map { atoms[$0].key })
                    || blocks(first, in: atoms, isSecond: false)
                    || blocks(second, in: atoms, isSecond: true)
                    || between.contains(where: { atoms[$0].endsSentence })
                    || isMeant(at: position, of: live, size: size, in: atoms)
                {
                    continue
                }
                for index in first { cuts[index] = true }
                step = size
                break
            }
            position += step
        }
        return cuts
    }

    // ADR 0008 D144
    /// Whether the `size` words at `position`, which come twice in a row, are repeated for weight and not by a slip.
    private static func isMeant(
        at position: Int, of live: [Int], size: Int, in atoms: [Atom]
    ) -> Bool {
        let words = live[position...].map { atoms[$0] }
        let copy = words.prefix(size)
        if copy.allSatisfy({ SmallWords.contains($0.word) }) {
            let isVerb = size == 1 && ["is", "was"].contains(words[0].key)
            return isVerb && isAsked(before: live[position], in: atoms)
        }
        let before = live[..<position].last.map { atoms[$0].key }
        let after = words.dropFirst(2 * size).prefix(size).map(\.key)
        if before == words[size - 1].key || after == copy.map(\.key) { return true }
        let end = size == 1 ? words[0] : words[2 * size - 1]
        return end.endsInPause || (size > 1 && !SmallWords.contains(words[0].word))
    }

    // ADR 0008 D144
    private static func isAsked(before index: Int, in atoms: [Atom]) -> Bool {
        atoms[..<index].reversed().prefix { !$0.endsSentence }
            .contains { ["what", "who", "where", "when", "why", "how"].contains($0.key) }
    }

    private static func blocks(_ copy: [Int], in atoms: [Atom], isSecond: Bool) -> Bool {
        for (place, index) in copy.enumerated() {
            let atom = atoms[index]
            if atom.endsSentence, !(isSecond && place == copy.count - 1) { return true }
            if negations.contains(atom.key) || ProtectedTokens.isNegation(atom.word) { return true }
            if atom.hasDigit || spelledNumbers.contains(atom.key) || atom.isAllCaps { return true }
            if atom.isCapitalized, !atom.isPronounI, !opensSentence(atoms, index) { return true }
        }
        return false
    }

    static func opensSentence(_ atoms: [Atom], _ index: Int) -> Bool {
        var before = index - 1
        while before >= 0, atoms[before].key.isEmpty {
            if atoms[before].endsSentence { return true }
            before -= 1
        }
        return before < 0 || atoms[before].endsSentence
    }

    // ADR 0008 D146
    private static func pieces(
        _ atoms: [Atom], _ cut: [Bool], in text: String
    ) -> (pieces: [ShapedPiece], dropped: [Range<Int>]) {
        var kept: [Kept] = []
        var capitalizes = false
        for (index, atom) in atoms.enumerated() {
            if cut[index] {
                if atom.isCapitalized, opensSentence(atoms, index) { capitalizes = true }
                // ADR 0019 D15
                if let mark = atom.mark(Atom.sentenceEnds), let last = kept.last, last.mark == nil,
                    closesSentence(atoms, cut, after: index)
                {
                    let before = atoms[last.index]
                    if before.mark(Atom.anyMarks) == nil {
                        kept[kept.count - 1].mark = mark
                    } else if before.endsInPause {
                        kept[kept.count - 1].mark = mark
                        kept[kept.count - 1].dropsPause = true
                    }
                }
                continue
            }
            var entry = Kept(index: index)
            if capitalizes, !atom.key.isEmpty {
                // ADR 0019 D15
                entry.capitalizes =
                    kept.last.map { $0.mark != nil || atoms[$0.index].endsSentence } ?? true
                capitalizes = false
            }
            kept.append(entry)
        }
        guard let first = atoms.first, let last = atoms.last, !kept.isEmpty else { return ([], []) }
        var output = ShapedPieces()
        var dropped: [Range<Int>] = []
        output.copy(text[text.startIndex..<first.text.startIndex], at: 0)
        for (place, entry) in kept.enumerated() {
            let atom = atoms[entry.index]
            if place > 0 {
                let previous = kept[place - 1].index
                output.copy(
                    text[atoms[previous].text.endIndex..<atoms[previous + 1].text.startIndex],
                    at: atoms[previous].range.upperBound)
            }
            var body = atom.text
            var closing: (text: Substring, offset: Int)?
            if entry.dropsPause, let pause = atom.mark(Atom.pauses) {
                body = atom.text[..<pause.text.startIndex]
                dropped.append(pause.offset..<(pause.offset + 1))
                closing = (pause.text.dropFirst(), pause.offset + 1)
            }
            if entry.capitalizes, let written = Atom.capitalized(body) {
                let start = atom.range.lowerBound
                output.write(written, over: start..<(start + body.utf16.count), origin: .cleanup)
            } else {
                output.copy(body, at: atom.range.lowerBound)
            }
            if let mark = entry.mark {
                output.copy(mark.text, at: mark.offset)
            }
            if let closing {
                output.copy(closing.text, at: closing.offset)
            }
        }
        output.copy(text[last.text.endIndex...], at: last.range.upperBound)
        return (output.pieces, dropped)
    }

    // ADR 0019 D15
    private static func closesSentence(_ atoms: [Atom], _ cut: [Bool], after index: Int) -> Bool {
        guard
            let next = atoms.indices[(index + 1)...].first(where: {
                !cut[$0] && !atoms[$0].key.isEmpty
            })
        else { return true }
        return Atom.capitalized(atoms[next].text) == nil && opensSentence(atoms, next)
    }

    private struct Kept {
        let index: Int
        var capitalizes = false
        var mark: (text: Substring, offset: Int)?
        var dropsPause = false
    }

    struct Atom {
        static let sentenceEnds: Set<Character> = [".", "?", "!"]
        static let anyMarks: Set<Character> = [".", "?", "!", ",", ";", ":"]
        static let pauses: Set<Character> = [",", ";", ":"]
        private static let closers: Set<Character> = ["\"", "'", ")", "]"]

        let text: Substring
        let range: Range<Int>
        let key: String

        init(_ text: Substring, at offset: Int) {
            self.text = text
            range = offset..<(offset + text.utf16.count)
            key = String(
                String.UnicodeScalarView(
                    text.lowercased().unicodeScalars.filter { Self.isAlphanumeric($0) }))
        }

        static func all(in text: String) -> [Atom] {
            var atoms: [Atom] = []
            var offset = 0
            var start: (index: String.Index, offset: Int)?
            for index in text.indices {
                let character = text[index]
                if character.isWhitespace {
                    if let open = start {
                        atoms.append(Atom(text[open.index..<index], at: open.offset))
                        start = nil
                    }
                } else if start == nil {
                    start = (index, offset)
                }
                offset += character.utf16.count
            }
            if let open = start {
                atoms.append(Atom(text[open.index...], at: open.offset))
            }
            return atoms
        }

        var endsSentence: Bool { mark(Self.sentenceEnds) != nil }

        var endsInPause: Bool { mark(Self.pauses) != nil }

        func mark(_ marks: Set<Character>) -> (text: Substring, offset: Int)? {
            var start = text.endIndex
            while start > text.startIndex, Self.closers.contains(text[text.index(before: start)]) {
                start = text.index(before: start)
            }
            guard start > text.startIndex else { return nil }
            let mark = text.index(before: start)
            guard marks.contains(text[mark]) else { return nil }
            return (text[mark...], range.lowerBound + text[..<mark].utf16.count)
        }

        var isCapitalized: Bool {
            text.drop(while: { "\"'(".contains($0) }).unicodeScalars.first?.properties
                .isUppercase == true
        }

        var isAllCaps: Bool {
            let letters = text.unicodeScalars.filter(Self.isLetter)
            return letters.count >= 2
                && letters.contains(where: \.properties.isUppercase)
                && !letters.contains {
                    $0.properties.isLowercase || $0.properties.generalCategory == .titlecaseLetter
                }
        }

        var isPronounI: Bool {
            let stripped = { (character: Character) in "\"'(,;:.?!".contains(character) }
            var core = text.drop(while: stripped)
            while let end = core.last, stripped(end) { core = core.dropLast() }
            if core == "I" { return true }
            guard core.count >= 3, core.first == "I", let apostrophe = core.dropFirst().first,
                apostrophe == "'" || apostrophe == "\u{2019}"
            else { return false }
            return core.dropFirst(2).allSatisfy { $0.isASCII && $0.isLowercase }
        }

        var hasDigit: Bool {
            text.unicodeScalars.contains {
                $0.properties.numericType == .decimal || $0.properties.numericType == .digit
            }
        }

        var word: String {
            let straight = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            let wordy = { (character: Character) in character.isLetter || character.isNumber }
            guard let first = straight.firstIndex(where: wordy),
                let last = straight.lastIndex(where: wordy)
            else { return "" }
            return String(straight[first...last])
        }

        // ADR 0008 D146
        static func capitalized(_ word: Substring) -> String? {
            let scalars = word.unicodeScalars
            guard let first = scalars.firstIndex(where: Self.isAlphanumeric),
                scalars[first].properties.isLowercase,
                !scalars.contains(where: {
                    $0.properties.isUppercase || $0.properties.generalCategory == .titlecaseLetter
                })
            else { return nil }
            let letter = String(scalars[first])
            let capital = letter.uppercased()
            guard capital.utf16.count == letter.utf16.count else { return nil }
            let before = String(String.UnicodeScalarView(scalars[..<first]))
            let after = String(String.UnicodeScalarView(scalars[scalars.index(after: first)...]))
            return before + capital + after
        }

        private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter,
                .otherLetter:
                true
            default:
                false
            }
        }

        private static func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
            isLetter(scalar) || scalar.properties.numericType != nil
        }
    }
}
