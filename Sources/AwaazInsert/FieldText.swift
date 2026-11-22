// ADR 0005 D224
/// Field text compared the way a paste read-back needs it.
public enum FieldText {
    // ADR 0005 D223
    static let anchorSlack = 2

    // ADR 0005 D222
    /// The text with stand-ins folded to plain characters; the object replacement character stays as it is.
    public static func normalized(_ text: String) -> String {
        var folded = ""
        for character in text {
            if character.isNewline {
                folded.append(character)
            } else if character.isWhitespace {
                folded.append(" ")
            } else {
                folded += fold(character)
            }
        }
        return folded
    }

    // ADR 0005 D221
    /// The UTF-16 range of pasted in value whose end lies within two units of one of anchors, ignoring whitespace after folding.
    public static func locate(
        _ pasted: String, in value: String, near anchors: [Int]
    ) -> Range<Int>? {
        let wanted = marks(pasted)
        let field = marks(value)
        guard !wanted.isEmpty, !anchors.isEmpty, field.count >= wanted.count else { return nil }
        let units = Array(value.utf16)
        let leading = pasted.prefix(while: \.isWhitespace).utf16.count
        let trailing = String(pasted.reversed().prefix(while: \.isWhitespace)).utf16.count
        var best: (range: Range<Int>, distance: Int)?
        var tied = false
        for start in 0...(field.count - wanted.count) {
            let last = start + wanted.count - 1
            let end = extend(field[last].range.upperBound, by: trailing, in: units, forward: true)
            let distance = anchors.map { abs(end - $0) }.min() ?? .max
            guard distance <= anchorSlack else { continue }
            guard (0..<wanted.count).allSatisfy({ matches(field[start + $0], wanted[$0]) })
            else { continue }
            let begin = extend(
                field[start].range.lowerBound, by: leading, in: units, forward: false)
            let range = begin..<end
            if let current = best {
                if distance < current.distance {
                    best = (range, distance)
                    tied = false
                } else if distance == current.distance, range != current.range {
                    tied = true
                }
            } else {
                best = (range, distance)
            }
        }
        return tied ? nil : best?.range
    }

    // ADR 0005 D70
    struct Mark: Equatable {
        var character: Character
        var range: Range<Int>
    }

    // ADR 0005 D220
    static let objectReplacement: Character = "\u{FFFC}"

    // ADR 0005 D219
    static func marks(_ text: String) -> [Mark] {
        var marks: [Mark] = []
        var offset = 0
        for character in text {
            let length = character.utf16.count
            if !character.isWhitespace {
                for folded in fold(character) {
                    marks.append(Mark(character: folded, range: offset..<(offset + length)))
                }
            }
            offset += length
        }
        return marks
    }

    private static func matches(_ field: Mark, _ pasted: Mark) -> Bool {
        field.character == pasted.character || field.character == objectReplacement
    }

    private static func extend(
        _ offset: Int, by count: Int, in units: [UInt16], forward: Bool
    ) -> Int {
        var offset = offset
        for _ in 0..<count {
            let index = forward ? offset : offset - 1
            guard units.indices.contains(index), isWhitespace(units[index]) else { break }
            offset += forward ? 1 : -1
        }
        return offset
    }

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        Unicode.Scalar(unit)?.properties.isWhitespace ?? false
    }

    private static func fold(_ character: Character) -> String {
        switch character {
        case "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2015}", "\u{2212}":
            "-"
        case "\u{2018}", "\u{2019}", "\u{201A}", "\u{201B}", "\u{2032}":
            "'"
        case "\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{2033}":
            "\""
        case "\u{2026}":
            "..."
        default:
            String(character)
        }
    }
}
