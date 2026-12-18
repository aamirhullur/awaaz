import Foundation

// ADR 0013 D452
/// What the whole-take pass computed of one window, per word, for the listen probe.
public struct ListenWindow: Sendable {
    public struct Word: Sendable, Equatable {
        public let text: String
        /// Encoder frames of the word's first and last letters, punctuation not counted.
        public let firstFrame: Int
        public let lastFrame: Int
        /// The least sure of the word's tokens.
        public let confidence: Float
        /// The most spread token's top-k softmax entropy over log k, from 0 (sure) to 1 (even).
        public let entropy: Float?
        /// Loudness of the word's samples and of the gap after it, dB of the mean square.
        public let energy: Float
        public let gapEnergy: Float?
        /// Encoder frames between this word and the next one, or the window's end.
        public let gapFrames: Int
        /// The encoder output averaged over the word's frames, then over its gap or the frame after.
        public let vector: [Float]
        public let gapVector: [Float]
    }

    /// The width of one encoder frame vector.
    public let dimension: Int
    public let frameSeconds: Double
    public let words: [Word]

    struct Token {
        let piece: String
        let frame: Int
        let confidence: Float
        let entropy: Float?

        var startsWord: Bool { piece.hasPrefix(" ") }
        var hasLetters: Bool { piece.contains { $0.isLetter || $0.isNumber } }
    }

    static func listening(
        to tokens: [Token], frames: Int, dimension: Int, frameSeconds: Double,
        samples: ArraySlice<Float>, samplesPerFrame: Int,
        encoder: (_ channel: Int, _ frame: Int) -> Float
    ) -> ListenWindow {
        var groups: [[Token]] = []
        for token in tokens {
            if token.startsWord || groups.isEmpty {
                groups.append([token])
            } else {
                groups[groups.count - 1].append(token)
            }
        }
        let spans = groups.map { group -> ClosedRange<Int> in
            let lettered = group.filter(\.hasLetters)
            let frames = (lettered.isEmpty ? group : lettered).map(\.frame)
            return frames.min()!...frames.max()!
        }
        var words: [Word] = []
        for (index, group) in groups.enumerated() {
            let span = spans[index]
            let first = max(0, min(span.lowerBound, frames - 1))
            let last = max(first, min(span.upperBound, frames - 1))
            let next =
                index + 1 < spans.count
                ? max(last + 1, min(spans[index + 1].lowerBound, frames)) : frames
            let gap = (last + 1)..<next
            let after = min(last + 1, frames - 1)
            let entropies = group.compactMap(\.entropy)
            words.append(
                Word(
                    text: group.map(\.piece).joined().trimmingCharacters(in: .whitespaces),
                    firstFrame: first, lastFrame: last,
                    confidence: group.map(\.confidence).min() ?? 0,
                    entropy: entropies.max(),
                    energy: loudness(
                        of: samples, frames: first..<(last + 1), samplesPerFrame: samplesPerFrame)
                        ?? -100,
                    gapEnergy: gap.isEmpty
                        ? nil
                        : loudness(of: samples, frames: gap, samplesPerFrame: samplesPerFrame),
                    gapFrames: gap.count,
                    vector: mean(of: first..<(last + 1), dimension: dimension, encoder: encoder),
                    gapVector: mean(
                        of: gap.isEmpty ? after..<(after + 1) : gap, dimension: dimension,
                        encoder: encoder)))
        }
        return ListenWindow(dimension: dimension, frameSeconds: frameSeconds, words: words)
    }

    static func mean(
        of frames: Range<Int>, dimension: Int, encoder: (_ channel: Int, _ frame: Int) -> Float
    ) -> [Float] {
        guard !frames.isEmpty else { return [Float](repeating: 0, count: dimension) }
        var sums = [Float](repeating: 0, count: dimension)
        for frame in frames {
            for channel in 0..<dimension {
                sums[channel] += encoder(channel, frame)
            }
        }
        let count = Float(frames.count)
        return sums.map { $0 / count }
    }

    static func loudness(
        of samples: ArraySlice<Float>, frames: Range<Int>, samplesPerFrame: Int
    ) -> Float? {
        let lower = samples.startIndex + frames.lowerBound * samplesPerFrame
        let upper = min(samples.endIndex, samples.startIndex + frames.upperBound * samplesPerFrame)
        guard lower < upper else { return nil }
        let power = samples[lower..<upper].reduce(0) { $0 + $1 * $1 } / Float(upper - lower)
        return 10 * log10(power + 1e-10)
    }

    static func entropy(ofLogits logits: [Float]) -> Float? {
        guard logits.count > 1, let top = logits.max() else { return nil }
        let weights = logits.map { exp($0 - top) }
        let total = weights.reduce(0, +)
        let spread = weights.reduce(Float(0)) { sum, weight in
            let p = weight / total
            return p > 0 ? sum - p * log(p) : sum
        }
        return spread / log(Float(logits.count))
    }
}

// ADR 0013 D452
/// Where the listen probe's windows go, a dev-only writer behind `--listen-probe`.
public protocol ListenSink: Sendable {
    /// One window the whole-take pass heard for `clip`, starting `start` seconds into it.
    func heard(_ window: ListenWindow, clip: String, from start: Double) async
}
