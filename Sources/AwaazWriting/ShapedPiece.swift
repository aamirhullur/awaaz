import AwaazCore

// ADR 0008 D122
enum ShapedPiece: Equatable {
    case copied(Range<Int>)
    case written(String, over: Range<Int>, origin: ShapedSpan.Origin)
}

// ADR 0008 D75
struct ShapedPieces {
    private(set) var text = ""
    private(set) var pieces: [ShapedPiece] = []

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

    mutating func write(_ written: String, over range: Range<Int>, origin: ShapedSpan.Origin) {
        guard !written.isEmpty else { return }
        text += written
        // ADR 0008 D86
        if case .written(let last, let over, let writer) = pieces.last, over == range,
            writer == origin
        {
            pieces[pieces.count - 1] = .written(last + written, over: range, origin: origin)
        } else {
            pieces.append(.written(written, over: range, origin: origin))
        }
    }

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
    // ADR 0008 D76
    func passed(through pieces: [ShapedPiece], removing cut: [Range<Int>] = []) -> ShapedText {
        var spans: [ShapedSpan] = []
        var text = ""
        var offset = 0
        func append(_ span: ShapedSpan) {
            // ADR 0008 D77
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
        // ADR 0008 D146
        let heardCut = cut.map(heardRange(under:)).filter { !$0.isEmpty }
        return ShapedText(heard: heard, text: text, spans: spans, removed: removed + heardCut)
    }

    // ADR 0008 D78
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
    // ADR 0008 D79
    func heardRange(of part: Range<Int>) -> Range<Int> {
        guard origin.keepsHeardPlaces else { return heardRange }
        let shift = heardRange.lowerBound - range.lowerBound
        return (part.lowerBound + shift)..<(part.upperBound + shift)
    }
}
