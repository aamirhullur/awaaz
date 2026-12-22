import Foundation

// ADR 0017 D58
struct TalkTurn: Sendable {
    struct Said: Sendable {
        let line: MeetingTalk.Line
        let sentence: TalkSentence
        let before: Int

        func quote(_ span: Range<Int>, naming name: Range<Int>) -> String {
            let start =
                name.lowerBound == span.lowerBound
                ? span.lowerBound
                : max(span.lowerBound, min(name.lowerBound, span.upperBound - TalkTurn.quoted))
            let stop = min(span.upperBound, max(name.upperBound, start + TalkTurn.quoted))
            let words = sentence.words[start..<stop]
            guard let first = words.first, let last = words.last else { return "" }
            let said = line.text[first.range.lowerBound..<last.range.upperBound]
            let before = start > span.lowerBound ? TalkTurn.cut : ""
            let after = stop < span.upperBound ? TalkTurn.cut : ""
            return "\(before)\(said)\(after)"
        }
    }

    static let near = 8.0
    static let quoted = 12
    static let cut = "..."
    static let longestAcknowledgement = 3

    let voice: MeetingTalk.Voice?
    let start: Double
    private(set) var end: Double
    private(set) var said: [Said] = []
    private(set) var words = 0

    private init(_ line: MeetingTalk.Line) {
        voice = line.voice
        start = line.start
        end = line.end
    }

    var isAcknowledgement: Bool {
        words <= Self.longestAcknowledgement
            && said.allSatisfy { said in
                said.sentence.keys.allSatisfy { TalkWords.acknowledgements.contains($0) }
            }
    }

    static func turns(of lines: [MeetingTalk.Line]) -> [TalkTurn] {
        var turns: [TalkTurn] = []
        for line in lines.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            let sentences = TalkSentence.split(line.text)
            guard !sentences.isEmpty else { continue }
            if let last = turns.last, last.voice == line.voice, line.start - last.end <= near {
                turns[turns.count - 1].add(sentences, of: line)
            } else {
                var turn = TalkTurn(line)
                turn.add(sentences, of: line)
                turns.append(turn)
            }
        }
        return turns
    }

    private mutating func add(_ sentences: [TalkSentence], of line: MeetingTalk.Line) {
        end = max(end, line.end)
        for sentence in sentences {
            said.append(Said(line: line, sentence: sentence, before: words))
            words += sentence.words.count
        }
    }
}
