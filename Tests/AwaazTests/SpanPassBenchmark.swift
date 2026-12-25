import AwaazCore
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazWriting

// ADR 0008 D76
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
nonisolated struct SpanPassBenchmark {
    static func linear(_ text: ShapedText, _ pieces: [ShapedPiece]) -> ShapedText {
        var spans: [ShapedSpan] = []
        var output = ""
        var offset = 0
        var first = 0
        let units = text.text.utf16
        var place = (index: units.startIndex, offset: 0)
        func move(to target: Int) -> String.Index {
            place = (units.index(place.index, offsetBy: target - place.offset), target)
            return place.index
        }
        func append(_ span: ShapedSpan) {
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
        func under(_ range: Range<Int>) -> ArraySlice<ShapedSpan> {
            while first < text.spans.count, text.spans[first].range.upperBound <= range.lowerBound {
                first += 1
            }
            return text.spans[first...].prefix { $0.range.lowerBound < range.upperBound }
        }
        for piece in pieces {
            switch piece {
            case .copied(let range):
                let start = move(to: range.lowerBound)
                output += text.text[start..<move(to: range.upperBound)]
                for span in under(range) {
                    let part = range.clamped(to: span.range)
                    let shifted = offset + part.lowerBound - range.lowerBound
                    append(
                        ShapedSpan(
                            range: shifted..<(shifted + part.count), origin: span.origin,
                            heardRange: span.heardRange(of: part)))
                }
                offset += range.count
            case .written(let written, let over, let origin):
                output += written
                let length = written.utf16.count
                let heard = under(over).filter { !$0.heardRange.isEmpty }
                    .map { $0.heardRange(of: over.clamped(to: $0.range)) }
                let lower = heard.map(\.lowerBound).min() ?? 0
                append(
                    ShapedSpan(
                        range: offset..<(offset + length), origin: origin,
                        heardRange: lower..<(heard.map(\.upperBound).max() ?? 0)))
                offset += length
            }
        }
        return ShapedText(heard: text.heard, text: output, spans: spans, removed: text.removed)
    }

    @Test(arguments: [500, 1_000, 2_000, 4_000])
    func passes(_ count: Int) {
        let matcher = RulesBenchmark.rules(1_000)
            .dictionary(for: RulesBenchmark.english, expandsSnippets: true)!
        let heard = RulesBenchmark.text(count, every: 4, of: 1_000)
        let once = matcher.correct(ShapedText(heard: heard))
        let offsets = TextToken.tokenize(once.text[...])
        var pieces = ShapedPieces()
        var offset = 0
        for (index, token) in offsets.enumerated() {
            let length = token.text.utf16.count
            if token.isWord, index % 10 == 0 {
                pieces.write("next", over: offset..<(offset + length), origin: .command)
            } else {
                pieces.copy(token.text, at: offset)
            }
            offset += length
        }
        let made = pieces.pieces
        let tag = "\(count) words, \(once.spans.count) spans, \(made.count) pieces"
        let present = RulesBenchmark.bench("pass: present, \(tag)") {
            once.passed(through: made)
        }
        let candidate = RulesBenchmark.bench("candidate: linear pass, \(tag)") {
            Self.linear(once, made)
        }
        #expect(present == candidate)
    }
}
