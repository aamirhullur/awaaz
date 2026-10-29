/// One change the dictionary made to a take's text as it was shaped: a replacement's written
/// side, or a dictionary word the matcher wrote over a near miss. A take keeps its changes so a
/// word that looks wrong weeks later can be traced to the rule that wrote it, and removed from
/// the take itself.
public struct DictionaryChange: Sendable, Hashable, Codable {
    /// The heard words it wrote over.
    public var heard: String
    /// What it wrote.
    public var written: String
    /// Where it sits in the shaped text, in UTF-16 code units.
    public var range: Range<Int>
    /// What wrote it: a replacement, or the matcher with the dictionary word.
    public var origin: ShapedSpan.Origin

    /// Creates a change.
    public init(heard: String, written: String, range: Range<Int>, origin: ShapedSpan.Origin) {
        self.heard = heard
        self.written = written
        self.range = range
        self.origin = origin
    }
}

extension ShapedText {
    /// What the dictionary changed, in order: one change per replacement or matcher span, the
    /// parts of one a later pass split rejoined, and none where it wrote back the heard words
    /// exactly. A rule that took words out leaves no span, so no change.
    public var dictionaryChanges: [DictionaryChange] {
        var parts: [ShapedSpan] = []
        for span in spans {
            switch span.origin {
            case .replacement, .matcher: break
            case .heard, .snippet, .command: continue
            }
            // A pass that copies part of a span keeps its origin and what it was written over.
            if let last = parts.last, last.origin == span.origin,
                last.heardRange == span.heardRange, last.range.upperBound == span.range.lowerBound
            {
                parts[parts.count - 1] = ShapedSpan(
                    range: last.range.lowerBound..<span.range.upperBound, origin: span.origin,
                    heardRange: span.heardRange)
            } else {
                parts.append(span)
            }
        }
        return parts.compactMap { span in
            let heard = heardText(in: span.heardRange)
            let written = text(in: span.range)
            guard heard != written else { return nil }
            return DictionaryChange(
                heard: heard, written: written, range: span.range, origin: span.origin)
        }
    }
}
