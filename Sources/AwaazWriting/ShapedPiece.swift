import AwaazCore

/// One part of what a shaping pass wrote: text copied from its input, or text it wrote over part
/// of its input. Ranges count UTF-16 code units of the pass's input.
enum ShapedPiece: Equatable {
    case copied(Range<Int>)
    case written(String, over: Range<Int>, origin: ShapedSpan.Origin)
}

/// A pass's output as it is built, text and pieces together, so a pass writes it the way it
/// wrote a plain string.
struct ShapedPieces {
    private(set) var text = ""
    private(set) var pieces: [ShapedPiece] = []

    /// Appends `part` of the input, which starts `offset` code units into it.
    mutating func copy(_ part: Substring, at offset: Int) {
        let length = part.utf16.count
        guard length > 0 else { return }
        text += part
        if case .copied(let last) = pieces.last, last.upperBound == offset {
            pieces[pieces.count - 1] = .copied(last.lowerBound..<(offset + length))
        } else {
            pieces.append(.copied(offset..<(offset + length)))
        }
    }

    /// Appends `written`, which a pass wrote over the input in `range`.
    mutating func write(_ written: String, over range: Range<Int>, origin: ShapedSpan.Origin) {
        guard !written.isEmpty else { return }
        text += written
        pieces.append(.written(written, over: range, origin: origin))
    }

    /// Removes the last character, from whichever piece holds it.
    mutating func removeLast() {
        guard let removed = text.popLast(), let last = pieces.popLast() else { return }
        switch last {
        case .copied(let range):
            let range = range.lowerBound..<(range.upperBound - removed.utf16.count)
            if !range.isEmpty { pieces.append(.copied(range)) }
        case .written(var written, let over, let origin):
            written.removeLast()
            if !written.isEmpty { pieces.append(.written(written, over: over, origin: origin)) }
        }
    }
}

extension ShapedText {
    /// This text after a pass that wrote `pieces`, each span carried through: a copied part keeps
    /// its spans, and a written part becomes one span over every heard word under it.
    func passed(through pieces: [ShapedPiece]) -> ShapedText {
        var spans: [ShapedSpan] = []
        var text = ""
        var offset = 0
        func append(_ span: ShapedSpan) {
            // Heard parts that follow on in both texts are one span, as before the pass.
            if let last = spans.last, last.origin == .heard, span.origin == .heard,
                last.range.upperBound == span.range.lowerBound,
                last.heardRange.upperBound == span.heardRange.lowerBound
            {
                spans[spans.count - 1] = ShapedSpan(
                    range: last.range.lowerBound..<span.range.upperBound, origin: .heard,
                    heardRange: last.heardRange.lowerBound..<span.heardRange.upperBound)
            } else {
                spans.append(span)
            }
        }
        for piece in pieces {
            switch piece {
            case .copied(let range):
                text += self.text(in: range)
                for span in self.spans where span.range.overlaps(range) {
                    let part = range.clamped(to: span.range)
                    let shifted = offset + part.lowerBound - range.lowerBound
                    append(
                        ShapedSpan(
                            range: shifted..<(shifted + part.count), origin: span.origin,
                            heardRange: span.heardRange(of: part)))
                }
                offset += range.count
            case .written(let written, let over, let origin):
                text += written
                let length = written.utf16.count
                append(
                    ShapedSpan(
                        range: offset..<(offset + length), origin: origin,
                        heardRange: heardRange(under: over)))
                offset += length
            }
        }
        return ShapedText(heard: heard, text: text, spans: spans)
    }

    /// The transcript under `range` of this text: from the first heard word to the last, or an
    /// empty range where nothing heard lies under it.
    private func heardRange(under range: Range<Int>) -> Range<Int> {
        var lower: Int?
        var upper: Int?
        for span in spans where span.range.overlaps(range) && !span.heardRange.isEmpty {
            let heard = span.heardRange(of: range.clamped(to: span.range))
            lower = min(lower ?? heard.lowerBound, heard.lowerBound)
            upper = max(upper ?? heard.upperBound, heard.upperBound)
        }
        guard let lower, let upper else { return 0..<0 }
        return lower..<upper
    }
}

extension ShapedSpan {
    /// The transcript under `part`, a range inside this span: the same stretch for a heard span,
    /// which is copied unit for unit, and all of what any other span was written over.
    func heardRange(of part: Range<Int>) -> Range<Int> {
        guard origin == .heard else { return heardRange }
        let shift = heardRange.lowerBound - range.lowerBound
        return (part.lowerBound + shift)..<(part.upperBound + shift)
    }
}
