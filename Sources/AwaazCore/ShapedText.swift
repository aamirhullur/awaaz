/// Text the shaping passes made from what the engine heard, with where each part of it came from:
/// the heard words themselves, a dictionary word the matcher wrote, a replacement, a snippet or a
/// spoken command. Learning from a fix reads it so that only words pasted as heard teach a rule,
/// with the heard words, not the pasted ones, as the rule's spoken side.
///
/// Every range counts UTF-16 code units, as Accessibility and NSRange do.
public struct ShapedText: Sendable, Hashable, Codable {
    /// The engine's transcript, before any pass.
    public let heard: String
    /// The text after the passes.
    public let text: String
    /// Consecutive spans that cover `text` exactly, in order.
    public let spans: [ShapedSpan]

    /// The transcript as heard, before any pass: one heard span over all of it.
    public init(heard: String) {
        let length = heard.utf16.count
        self.heard = heard
        text = heard
        spans =
            length == 0
            ? [] : [ShapedSpan(range: 0..<length, origin: .heard, heardRange: 0..<length)]
    }

    /// Creates shaped text from its parts; the passes build it.
    public init(heard: String, text: String, spans: [ShapedSpan]) {
        self.heard = heard
        self.text = text
        self.spans = spans
    }

    /// The spans that share at least one code unit with `range`, or the one that holds an empty
    /// `range`.
    public func spans(overlapping range: Range<Int>) -> [ShapedSpan] {
        spans.filter { span in
            range.isEmpty
                ? span.range.contains(range.lowerBound)
                : span.range.overlaps(range)
        }
    }

    /// Where the text in `range` was heard, when every part of it went in as heard: the range of
    /// the transcript it was copied from. Nil when any part of it came from a pass, or when
    /// `range` is not wholly inside the text.
    public func heardRange(of range: Range<Int>) -> Range<Int>? {
        guard range.lowerBound >= 0, range.upperBound <= text.utf16.count else { return nil }
        let covering = spans(overlapping: range)
        guard !covering.isEmpty, covering.allSatisfy({ $0.origin == .heard }) else { return nil }
        // A heard span is copied unit for unit, so an offset into it is the same offset into
        // the transcript; spans that touch are contiguous in the transcript only when the
        // passes removed nothing between them, which the joined range must then check.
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
        /// A dictionary word the matcher wrote over a run of heard words; `term` is the word as
        /// the person wrote it in their dictionary or a replacement's written side.
        case matcher(term: String)
        /// A replacement's written side, over the words its spoken side matched.
        case replacement(Replacement)
        /// A snippet's text, over the words of its trigger.
        case snippet(Snippet)
        /// A line break a spoken command put in, over the words of the command.
        case command
    }

    /// Where the span sits in the shaped text.
    public let range: Range<Int>
    public let origin: Origin
    /// The part of the transcript the span came from: for a heard span the same text, for the
    /// rest the heard words the pass wrote over. Empty when the span stands in for nothing heard.
    public let heardRange: Range<Int>

    /// Creates a span.
    public init(range: Range<Int>, origin: Origin, heardRange: Range<Int>) {
        self.range = range
        self.origin = origin
        self.heardRange = heardRange
    }
}
