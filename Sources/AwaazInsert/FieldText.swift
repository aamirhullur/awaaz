// ADR 0005 D224
/// Field text compared the way a paste read-back needs it.
public enum FieldText {
    // ADR 0005 D223
    static let anchorSlack = 2

    // ADR 0005 D221
    /// The UTF-16 range of pasted in value whose end lies within two units of one of anchors, ignoring whitespace after folding.
    public static func locate(
        _ pasted: String, in value: String, near anchors: [Int]
    ) -> Range<Int>? {
        let wanted = marks(pasted)
        let field = marks(value)
        guard !wanted.isEmpty, field.count >= wanted.count else { return nil }
        let units = Array(value.utf16)
        let leading = pasted.prefix(while: \.isWhitespace).utf16.count
        let trailing = String(pasted.reversed().prefix(while: \.isWhitespace)).utf16.count
        var found: [(range: Range<Int>, distance: Int)] = []
        for start in 0...(field.count - wanted.count) {
            let candidate = field[start..<(start + wanted.count)]
            let lower = candidate[start].range.lowerBound
            let upper = candidate[start + wanted.count - 1].range.upperBound
            let end = upper + units[upper...].prefix(trailing).prefix(while: isWhitespace).count
            guard let distance = anchors.map({ abs(end - $0) }).min(), distance <= anchorSlack,
                zip(candidate, wanted).allSatisfy({
                    $0.character == $1.character || $0.character == objectReplacement
                })
            else { continue }
            let before = units[..<lower].suffix(leading).reversed()
            found.append((lower - before.prefix(while: isWhitespace).count..<end, distance))
        }
        let nearest = found.map(\.distance).min()
        let ranges = Set(found.filter { $0.distance == nearest }.map(\.range))
        return ranges.count == 1 ? ranges.first : nil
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

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        Unicode.Scalar(unit)?.properties.isWhitespace ?? false
    }

    // ADR 0005 D222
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
