import AwaazCore
import Foundation

// ADR 0007 D118
struct StoredHeardWords: Codable {
    var words: [HeardWord]

    init(_ words: [HeardWord]) {
        self.words = words
    }

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var words: [HeardWord] = []
        while !container.isAtEnd {
            let text = try container.decode(String.self)
            let start = try container.decode(Int.self)
            let end = try container.decode(Int.self)
            let confidence = try container.decode(Int.self)
            let count = try container.decode(Int.self)
            var alternatives: [HeardWord.Alternative] = []
            for _ in 0..<max(0, count) {
                let written = try container.decode(String.self)
                let score = try container.decode(Int.self)
                alternatives.append(HeardWord.Alternative(text: written, score: Self.share(score)))
            }
            words.append(
                HeardWord(
                    text: text, start: Double(start) / 1000, end: Double(end) / 1000,
                    confidence: Self.share(confidence), alternatives: alternatives))
        }
        self.words = words
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        for word in words {
            try container.encode(word.text)
            try container.encode(try wholeThousandths(word.start, of: word))
            try container.encode(try wholeThousandths(word.end, of: word))
            try container.encode(try wholeThousandths(Double(word.confidence), of: word))
            try container.encode(word.alternatives.count)
            for alternative in word.alternatives {
                try container.encode(alternative.text)
                try container.encode(try wholeThousandths(Double(alternative.score), of: word))
            }
        }
    }

    private static func share(_ thousandths: Int) -> Float {
        Float(thousandths) / 1000
    }
}

// ADR 0007 D118
func wholeThousandths(_ value: Double, of word: Any) throws -> Int {
    guard let thousandths = Int(exactly: (value * 1000).rounded()) else {
        throw EncodingError.invalidValue(
            word,
            EncodingError.Context(
                codingPath: [], debugDescription: "a word's time or score is not a finite number"))
    }
    return thousandths
}
