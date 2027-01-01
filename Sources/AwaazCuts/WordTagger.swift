import AwaazWriting
import Foundation

// ADR 0019 D4
struct WordTagger: Sendable {
    enum Stop: Error, Equatable {
        case deadline
        case wrongScoreCount
    }

    struct Chunk {
        let words: Range<Int>
        let tokens: [[Int32]]
    }

    static let tokenizerName = "tokenizer.json"
    static let runtimeName = "runtime.json"

    let tokenizer: CutTokenizer
    let runtime: CutRuntime
    let scorer: any CutScoring
    var now: @Sendable () -> ContinuousClock.Instant = { .now }

    static func load(from directory: URL) throws -> WordTagger {
        let runtime = try JSONDecoder().decode(
            CutRuntime.self, from: Data(contentsOf: directory.appending(path: runtimeName)))
        let tokenizer = try CutTokenizer(
            json: Data(contentsOf: directory.appending(path: tokenizerName)))
        let model = try CutModel(in: directory)
        _ = try model.pCut(tokenizer.line(["Warm", "up."]).ids)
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
        guard scores.count == line.ids.count else { throw Stop.wrongScoreCount }
        // ADR 0019 D2
        return Set(
            zip(chunk.words, line.firstTokens).compactMap { (word, first) -> Int? in
                guard let first, scores[first] >= runtime.threshold else { return nil }
                return word
            })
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
        func count(_ words: [[Int32]]) -> Int { words.reduce(0) { $0 + $1.count } }
        var sentences: [Range<Int>] = []
        var start = segment.lowerBound
        for word in segment where text.endsSentence[word] {
            sentences.append(start..<(word + 1))
            start = word + 1
        }
        if start < segment.upperBound { sentences.append(start..<segment.upperBound) }
        var units: [Range<Int>] = []
        for sentence in sentences {
            let whole = try sentence.map { try tokens($0, starting: $0 == sentence.lowerBound) }
            units += count(whole) <= room ? [sentence] : sentence.map { $0..<($0 + 1) }
        }
        var chunks: [Chunk] = []
        var used = 0
        for unit in units {
            let joined = try unit.map { try tokens($0, starting: false) }
            if let last = chunks.last, used + count(joined) <= room {
                chunks[chunks.count - 1] = Chunk(
                    words: last.words.lowerBound..<unit.upperBound, tokens: last.tokens + joined)
                used += count(joined)
            } else {
                let fresh = try unit.map { try tokens($0, starting: $0 == unit.lowerBound) }
                chunks.append(Chunk(words: unit, tokens: fresh))
                used = count(fresh)
            }
        }
        return chunks
    }
}
