import AwaazWriting
import Foundation

// ADR 0019 D4
struct WordTagger: Sendable {
    enum Stop: Error, Equatable {
        case deadline
        case scores(expected: Int, got: Int)
    }

    struct Chunk: Equatable {
        let words: Range<Int>
        let tokens: [[Int32]]
    }

    let tokenizer: CutTokenizer
    let runtime: CutRuntime
    let scorer: any CutScoring
    var now: @Sendable () -> ContinuousClock.Instant = { .now }

    static func load(from directory: URL) throws -> WordTagger {
        let (model, tokenizer, runtime) = try CutModel.load(from: directory)
        return WordTagger(tokenizer: tokenizer, runtime: runtime, scorer: model)
    }

    func cuts(in text: CutWords, by deadline: ContinuousClock.Instant) throws -> Set<Int> {
        var cuts = Set<Int>()
        for segment in text.segments {
            var marked = Set<Int>()
            for chunk in try chunks(of: segment, in: text, by: deadline) {
                // ADR 0019 D9
                guard now() < deadline else { throw Stop.deadline }
                let found = try self.cuts(in: chunk)
                guard now() < deadline else { throw Stop.deadline }
                // ADR 0019 D7
                if found.count < chunk.words.count { marked.formUnion(found) }
            }
            // ADR 0019 D7
            guard marked.count < segment.count else { continue }
            // ADR 0019 D16
            cuts.formUnion(CutReason.reasoned(marked, in: text.words[segment]))
        }
        return cuts
    }

    // ADR 0019 D4
    private func cuts(in chunk: Chunk) throws -> Set<Int> {
        let line = tokenizer.line(encoded: chunk.tokens)
        let scores = try scorer.pCut(line.ids)
        guard scores.count == line.ids.count else {
            throw Stop.scores(expected: line.ids.count, got: scores.count)
        }
        var cuts = Set<Int>()
        for (place, first) in line.firstTokens.enumerated() {
            // ADR 0019 D2
            guard let first, scores[first] >= runtime.threshold else { continue }
            cuts.insert(chunk.words.lowerBound + place)
        }
        return cuts
    }

    // ADR 0019 D5
    func chunks(
        of segment: Range<Int>, in text: CutWords, by deadline: ContinuousClock.Instant
    ) throws -> [Chunk] {
        let room = runtime.maxTokens - 2
        guard room > 0 else { return [] }
        func encoded(_ word: Int, spaced: Bool) throws -> [Int32] {
            // ADR 0019 D9
            guard now() < deadline else { throw Stop.deadline }
            return Array(tokenizer.encode(text.words[word], spaced: spaced).prefix(room))
        }
        let spaced = try segment.map { try encoded($0, spaced: true) }
        func tokens(_ word: Int, starting: Bool) throws -> [Int32] {
            guard starting else { return spaced[word - segment.lowerBound] }
            return try encoded(word, spaced: false)
        }
        var sentences: [Range<Int>] = []
        var start = segment.lowerBound
        for word in segment where text.endsSentence[word] {
            sentences.append(start..<(word + 1))
            start = word + 1
        }
        if start < segment.upperBound { sentences.append(start..<segment.upperBound) }
        var units: [Range<Int>] = []
        for sentence in sentences {
            let cost = try sentence.reduce(0) {
                try $0 + tokens($1, starting: $1 == sentence.lowerBound).count
            }
            units += cost <= room ? [sentence] : sentence.map { $0..<($0 + 1) }
        }
        var chunks: [Chunk] = []
        var open: (words: Range<Int>, tokens: [[Int32]], used: Int)?
        for unit in units {
            let extra = try unit.reduce(0) { try $0 + tokens($1, starting: false).count }
            if let current = open, current.used + extra <= room {
                open = try (
                    current.words.lowerBound..<unit.upperBound,
                    current.tokens + unit.map { try tokens($0, starting: false) },
                    current.used + extra
                )
                continue
            }
            if let current = open {
                chunks.append(Chunk(words: current.words, tokens: current.tokens))
            }
            let fresh = try unit.map { try tokens($0, starting: $0 == unit.lowerBound) }
            open = (unit, fresh, fresh.reduce(0) { $0 + $1.count })
        }
        if let current = open { chunks.append(Chunk(words: current.words, tokens: current.tokens)) }
        return chunks
    }
}
