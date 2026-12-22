// ADR 0009 D172
/// Text the shaping passes made from what the engine heard, with where each part of it came from.
public struct ShapedText: Sendable, Hashable, Codable {
    /// The engine's transcript, before any pass.
    public let heard: String
    /// The text after the passes.
    public let text: String
    /// Consecutive spans that cover `text` exactly, in order.
    public let spans: [ShapedSpan]
    /// The transcript ranges a pass took out of the text with nothing written over them, in the order they were removed.
    public let removed: [Range<Int>]

    /// The transcript as heard, before any pass: one heard span over all of it.
    public init(heard: String) {
        let length = heard.utf16.count
        self.heard = heard
        text = heard
        spans =
            length == 0
            ? [] : [ShapedSpan(range: 0..<length, origin: .heard, heardRange: 0..<length)]
        removed = []
    }

    /// Creates shaped text from its parts; the passes build it.
    public init(heard: String, text: String, spans: [ShapedSpan], removed: [Range<Int>] = []) {
        self.heard = heard
        self.text = text
        self.spans = spans
        self.removed = removed
    }

    /// The spans that share at least one code unit with `range`, or the one that holds an empty `range`.
    public func spans(overlapping range: Range<Int>) -> [ShapedSpan] {
        spans.filter { span in
            range.isEmpty
                ? span.range.contains(range.lowerBound)
                : span.range.overlaps(range)
        }
    }

    /// The transcript range the text in `range` was copied from; nil when any part came from a pass that changed its letters' places, or `range` is not wholly inside the text.
    public func heardRange(of range: Range<Int>) -> Range<Int>? {
        guard range.lowerBound >= 0, range.upperBound <= text.utf16.count else { return nil }
        let covering = spans(overlapping: range)
        guard !covering.isEmpty, covering.allSatisfy(\.origin.keepsHeardPlaces) else { return nil }
        // ADR 0008 D14
        var lower: Int?
        var upper = 0
        var expected: Int?
        for span in covering {
            let start = max(range.lowerBound, span.range.lowerBound)
            let end = min(range.upperBound, span.range.upperBound)
            let heardStart = span.heardRange.lowerBound + (start - span.range.lowerBound)
            let heardEnd = span.heardRange.lowerBound + (end - span.range.lowerBound)
            if let expected, expected != heardStart { return nil }
            lower = lower ?? heardStart
            upper = heardEnd
            expected = heardEnd
        }
        return lower.map { $0..<upper }
    }

    /// The transcript text in `range`, a range of `heard`.
    public func heardText(in range: Range<Int>) -> String {
        Self.slice(heard, range)
    }

    /// The shaped text in `range`, a range of `text`.
    public func text(in range: Range<Int>) -> String {
        Self.slice(text, range)
    }

    private static func slice(_ string: String, _ range: Range<Int>) -> String {
        let units = string.utf16
        let lower = units.index(
            units.startIndex, offsetBy: max(0, min(range.lowerBound, units.count)))
        let upper = units.index(
            units.startIndex, offsetBy: max(0, min(range.upperBound, units.count)))
        return String(units[lower..<upper]) ?? ""
    }
}

/// One part of shaped text and where it came from.
public struct ShapedSpan: Sendable, Hashable, Codable {
    /// What wrote a span.
    public enum Origin: Sendable, Hashable, Codable {
        /// Copied from the transcript as the engine heard it.
        case heard
        /// A dictionary word the matcher wrote over heard words; `term` is as the person wrote it in their dictionary or a replacement.
        case matcher(term: String)
        /// A replacement's written side, over the words its spoken side matched.
        case replacement(Replacement)
        /// A snippet's text, over the words of its trigger.
        case snippet(Snippet)
        /// A line break a spoken command put in, or a mark a spoken list put in, over the words that asked for it.
        case command
        /// A word the cleanup rewrote, over the word as heard: the capital of a sentence whose first word it removed. Its letters line up with the heard word's one for one.
        case cleanup

        // ADR 0008 D146
        /// Whether each code unit of the span sits where its heard counterpart does, so a part of it maps onto the transcript by offset.
        public var keepsHeardPlaces: Bool {
            switch self {
            case .heard, .cleanup: true
            case .matcher, .replacement, .snippet, .command: false
            }
        }
    }

    /// Where the span sits in the shaped text.
    public let range: Range<Int>
    public let origin: Origin
    /// The transcript part the span came from: the same text for a heard span, else the words the pass wrote over; empty when none.
    public let heardRange: Range<Int>

    /// Creates a span.
    public init(range: Range<Int>, origin: Origin, heardRange: Range<Int>) {
        self.range = range
        self.origin = origin
        self.heardRange = heardRange
    }
}
