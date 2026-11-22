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
        let text: String
        let spaced: Bool
    }

    let segments: [Segment]

    init(said: String, written: String) {
        self.init(said: Self.tokens(in: said), written: Self.tokens(in: written))
    }

    // ADR 0011 D215
    init(said: [Token], written: [Token]) {
        let lengths = Self.commonLengths(said, written)
        var tokens: [(Segment.Kind, Token)] = []
        var i = 0
        var j = 0
        while i < said.count || j < written.count {
            if i < said.count, j < written.count, Self.matches(said[i], written[j]) {
                tokens.append((.kept, written[j]))
                i += 1
                j += 1
            } else if j == written.count
                || (i < said.count && lengths[i + 1][j] >= lengths[i][j + 1])
            {
                tokens.append((.removed, said[i]))
                i += 1
            } else {
                tokens.append((.added, written[j]))
                j += 1
            }
        }
        segments = Self.runs(of: tokens)
    }

    var result: [Segment] {
        segments.filter { $0.kind != .removed }
    }

    var resultText: String {
        Self.joined(result)
    }

    var saidText: String {
        Self.joined(segments.filter { $0.kind != .added })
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

    static func joined(_ segments: [Segment]) -> String {
        var text = ""
        for segment in segments {
            if segment.spaced, !text.isEmpty {
                text += " "
            }
            text += segment.text
        }
        return text
    }

    private static let closing: Set<Character> = [".", ",", "?", "!", ";", ":"]

    private static func matches(_ said: Token, _ written: Token) -> Bool {
        said.text.lowercased() == written.text.lowercased()
    }

    private static func commonLengths(_ said: [Token], _ written: [Token]) -> [[Int]] {
        var lengths = Array(
            repeating: Array(repeating: 0, count: written.count + 1), count: said.count + 1)
        for i in stride(from: said.count - 1, through: 0, by: -1) {
            for j in stride(from: written.count - 1, through: 0, by: -1) {
                lengths[i][j] =
                    matches(said[i], written[j])
                    ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        return lengths
    }

    private static func runs(of tokens: [(Segment.Kind, Token)]) -> [Segment] {
        var segments: [Segment] = []
        for (kind, token) in tokens {
            if let last = segments.last, last.kind == kind {
                segments[segments.count - 1] = Segment(
                    kind: kind, text: last.text + (token.spaced ? " " : "") + token.text,
                    spaced: last.spaced)
            } else {
                segments.append(Segment(kind: kind, text: token.text, spaced: token.spaced))
            }
        }
        return segments
    }
}
