nonisolated struct WordChanges: Equatable {
    struct Token: Equatable {
        let text: String
        let spaced: Bool
    }

    struct Segment: Equatable {
        enum Kind: Equatable {
            case kept
            case removed
            case added
        }

        let kind: Kind
        var text: String
        let spaced: Bool
    }

    let segments: [Segment]

    init(said: String, written: String) {
        self.init(said: Self.tokens(in: said), written: Self.tokens(in: written))
    }

    // ADR 0011 D215
    init(said: [Token], written: [Token]) {
        let common = CommonRun(said, written)
        var tokens: [(Segment.Kind, Token)] = []
        var i = 0
        var j = 0
        while i < said.count || j < written.count {
            if i < said.count, j < written.count, common.matches(i, j) {
                tokens.append((.kept, written[j]))
                i += 1
                j += 1
            } else if j == written.count || (i < said.count && common.canDrop(i, at: j)) {
                tokens.append((.removed, said[i]))
                i += 1
            } else {
                tokens.append((.added, written[j]))
                j += 1
            }
        }
        segments = Self.runs(of: tokens)
    }

    // ADR 0011 D216
    static func tokens(in text: String) -> [Token] {
        var tokens: [Token] = []
        for word in text.split(whereSeparator: \.isWhitespace) {
            var body = Substring(word)
            var trailing: [Token] = []
            while let last = body.last, closing.contains(last), body.count > 1 {
                trailing.insert(Token(text: String(last), spaced: false), at: 0)
                body = body.dropLast()
            }
            tokens.append(Token(text: String(body), spaced: true))
            tokens.append(contentsOf: trailing)
        }
        return tokens
    }

    private static let closing: Set<Character> = [".", ",", "?", "!", ";", ":"]

    private static func runs(of tokens: [(Segment.Kind, Token)]) -> [Segment] {
        var segments: [Segment] = []
        for (kind, token) in tokens {
            if segments.last?.kind == kind {
                segments[segments.count - 1].text += (token.spaced ? " " : "") + token.text
            } else {
                segments.append(Segment(kind: kind, text: token.text, spaced: token.spaced))
            }
        }
        return segments
    }

    // ADR 0011 D215
    private struct CommonRun {
        private let said: [Int?]
        private let written: [Int]
        private let width: Int
        private let rows: [UInt64]

        init(_ said: [Token], _ written: [Token]) {
            var numbers: [String: Int] = [:]
            let written = written.map { token in
                let word = token.text.lowercased()
                let number = numbers[word] ?? numbers.count
                numbers[word] = number
                return number
            }
            let said = said.map { numbers[$0.text.lowercased()] }
            let width = (said.count + 63) / 64
            var places = [UInt64](repeating: 0, count: numbers.count * width)
            for (place, number) in said.reversed().enumerated() {
                guard let number else { continue }
                places[number * width + place / 64] |= 1 << UInt64(place % 64)
            }
            var rows = [UInt64](repeating: .max, count: (written.count + 1) * width)
            for j in written.indices.reversed() {
                var carry: UInt64 = 0
                for part in 0..<width {
                    let below = rows[(j + 1) * width + part]
                    let hits = below & places[written[j] * width + part]
                    let (sum, over) = below.addingReportingOverflow(hits)
                    let (carried, overAgain) = sum.addingReportingOverflow(carry)
                    carry = over || overAgain ? 1 : 0
                    rows[j * width + part] = carried | (below & ~hits)
                }
            }
            self.said = said
            self.written = written
            self.width = width
            self.rows = rows
        }

        func matches(_ i: Int, _ j: Int) -> Bool { said[i] == written[j] }

        func canDrop(_ i: Int, at j: Int) -> Bool {
            let place = said.count - 1 - i
            return rows[j * width + place / 64] >> UInt64(place % 64) & 1 == 1
        }
    }
}
