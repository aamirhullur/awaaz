// ADR 0020 D1
/// Picks the promises, decisions and open questions of a call or a take, in the words said.
public enum SaidLines {
    public enum Kind: Sendable, Hashable {
        /// A promise: "I will send the draft over by Friday afternoon."
        case willDo
        /// Something settled: "Then the beta goes out on the twentieth."
        case decided
        /// A question nobody could answer: "Who tells support about the new help page?"
        case leftOpen
    }

    /// What one person said until somebody else spoke.
    public struct Turn: Sendable, Hashable {
        /// Who spoke: 0 is the person whose Mac this is, and every other number is somebody else.
        public let speaker: Int
        public let text: String

        public init(speaker: Int, text: String) {
            self.speaker = speaker
            self.text = text
        }
    }

    public struct Pick: Sendable, Hashable {
        /// The turn's place in the list that was passed in, 0 for a take.
        public let turn: Int
        /// The line inside that turn's text.
        public let range: Range<String.Index>
        public let kind: Kind
    }

    // ADR 0020 D8
    /// The most lines one call or take gives.
    public static let most = 6

    /// The lines of a call, in the order they were said.
    public static func picks(inCall turns: [Turn], atMost limit: Int = most) -> [Pick] {
        best(candidates(in: SaidCall(turns), isTake: false), limit)
    }

    /// The lines of one dictated take, in the order they were said. It never gives `leftOpen`.
    public static func picks(inTake text: String, atMost limit: Int = most) -> [Pick] {
        best(candidates(in: SaidCall([Turn(speaker: 0, text: text)]), isTake: true), limit)
    }
}

extension SaidLines {
    private struct Candidate {
        let pick: Pick
        let score: Int
    }

    private static func candidates(in call: SaidCall, isTake: Bool) -> [Candidate] {
        call.turns.indices.flatMap { index -> [Candidate] in
            let sentences = call.turns[index].sentences
            let question = call.question(before: index)
            let reaction = call.reaction(to: index)
            return sentences.indices.compactMap { place -> Candidate? in
                let sentence = sentences[place]
                guard sentence.words.count > 2 else { return nil }
                let decision = sentence.decision(
                    after: isTake || place == 0 ? nil : sentences[place - 1], reaction: reaction,
                    answersQuestion: place == 0 && question != nil)
                let promise = sentence.promise(
                    isRequested: question?.requestsSomething ?? false, inTake: isTake)
                let isLast = place == sentences.count - 1
                let found: (kind: Kind, score: Int)
                if let decision, decision >= promise ?? 0 {
                    found = (.decided, decision)
                } else if let promise {
                    found = (.willDo, promise)
                } else if !isTake, isLast, sentence.asksOpenly,
                    call.leavesOpen(sentence, askedIn: index)
                {
                    found = (.leftOpen, 3)
                } else {
                    return nil
                }
                return Candidate(
                    pick: Pick(turn: index, range: sentence.shown, kind: found.kind),
                    score: found.score)
            }
        }
    }

    // ADR 0020 D8
    private static func best(_ candidates: [Candidate], _ limit: Int) -> [Pick] {
        candidates.indices
            .sorted { (-candidates[$0].score, $0) < (-candidates[$1].score, $1) }
            .prefix(max(limit, 0)).sorted().map { candidates[$0].pick }
    }
}
