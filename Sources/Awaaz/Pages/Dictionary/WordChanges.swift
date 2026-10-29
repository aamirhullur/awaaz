/// What the writer did to a take, word by word: the words it kept, the ones it dropped from what
/// was said and the ones it wrote, in reading order, as the Apps page's sample shows them.
nonisolated struct WordChanges: Equatable {
    /// One word or punctuation mark, and whether a space comes before it.
    struct Token: Equatable {
        let text: String
        let spaced: Bool
    }

    /// A run of words that all changed the same way.
    struct Segment: Equatable {
        enum Kind: Equatable {
            /// Said and written.
            case kept
            /// Said, then dropped by the writer.
            case removed
            /// Written by the writer, not said.
            case added
        }

        let kind: Kind
        /// The run's words with the spaces between them, without the one before the run.
        let text: String
        /// Whether a space comes before the run.
        let spaced: Bool
    }

    /// Every run in reading order; where the writer swapped words, the dropped run comes first.
    let segments: [Segment]

    /// The changes from what was said to what was written.
    init(said: String, written: String) {
        self.init(said: Self.tokens(in: said), written: Self.tokens(in: written))
    }

    /// The changes between two token lists, by their longest common run of words. Words match
    /// whatever their case, and a kept word reads as written, so a capital the writer added is
    /// not counted as a change.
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

    /// The runs a reader sees with the changes hidden: what was kept and what was added.
    var result: [Segment] {
        segments.filter { $0.kind != .removed }
    }

    /// The written text, put back together from the kept and added runs.
    var resultText: String {
        Self.joined(result)
    }

    /// The said text, put back together from the kept and removed runs; kept words read as
    /// written, so only their case can differ from what was said.
    var saidText: String {
        Self.joined(segments.filter { $0.kind != .added })
    }

    /// Splits text into words at whitespace and splits off the punctuation that closes a word,
    /// so a period or question mark the writer added reads as its own change.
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

    /// Runs as one line of text, a space before each spaced run but the first.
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

    /// The punctuation split off the end of a word.
    private static let closing: Set<Character> = [".", ",", "?", "!", ";", ":"]

    private static func matches(_ said: Token, _ written: Token) -> Bool {
        said.text.lowercased() == written.text.lowercased()
    }

    /// `lengths[i][j]` is the longest common run of `said[i...]` and `written[j...]`.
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

    /// Neighbouring tokens that changed the same way, merged into one run each.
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
