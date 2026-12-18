import Foundation

// ADR 0002 D192
/// One word as the recognizer heard it, with when it was emitted, how sure the engine was, and what else it nearly wrote.
public struct HeardWord: Sendable, Equatable, Codable {
    /// A piece the engine nearly wrote in the word's place, and its probability, 0 to 1.
    public struct Alternative: Sendable, Equatable, Codable {
        public var text: String
        public var score: Float

        /// Creates an alternative.
        public init(text: String, score: Float) {
            self.text = text
            self.score = score
        }
    }

    /// The word as the text writes it, with any punctuation the engine put after it.
    public var text: String
    /// When the engine emitted the word, in seconds from the audio's start: an emission time, which can sit a little after the word was spoken, not an alignment.
    public var start: Double
    /// When the word's last part was emitted, or the audio ended, in seconds from the audio's start.
    public var end: Double
    /// The engine's lowest token confidence in the word, 0 to 1.
    public var confidence: Float
    // ADR 0002 D193
    /// The word as the engine nearly wrote it, most likely first; empty when the engine was sure or gave none.
    public var alternatives: [Alternative]

    /// Creates a word.
    public init(
        text: String, start: Double, end: Double, confidence: Float,
        alternatives: [Alternative] = []
    ) {
        self.text = text
        self.start = start
        self.end = end
        self.confidence = confidence
        self.alternatives = alternatives
    }

    // ADR 0002 D192
    /// `words` written as `text` writes them, or nil when they are not the same words in the same order or do not join with single spaces into `text`.
    public static func aligned(_ words: [HeardWord], to text: String) -> [HeardWord]? {
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, !parts.isEmpty, parts.joined(separator: " ") == text else {
            return nil
        }
        var next = 0
        var aligned: [HeardWord] = []
        aligned.reserveCapacity(words.count)
        for word in words {
            let count = word.text.split(whereSeparator: \.isWhitespace).count
            guard count > 0 else { return nil }
            guard next + count <= parts.count else { return nil }
            let written = parts[next..<(next + count)].joined(separator: " ")
            guard key(of: written) == key(of: word.text) else { return nil }
            var word = word
            word.text = written
            aligned.append(word)
            next += count
        }
        return next == parts.count ? aligned : nil
    }

    private static func key(of text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
