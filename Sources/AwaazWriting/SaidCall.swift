// ADR 0020 D6
enum SaidReaction: Int {
    case objects = -1
    case silent
    case goesAlong
    case approves
}

struct SaidCall {
    struct Turn {
        let speaker: Int
        let sentences: [SaidSentence]
    }

    let turns: [Turn]

    init(_ turns: [SaidLines.Turn]) {
        self.turns = turns.map {
            Turn(speaker: $0.speaker, sentences: SaidSentence.all(in: $0.text))
        }
    }

    // ADR 0020 D3
    func question(before index: Int) -> SaidSentence? {
        let turn = turns[max(0, index - 2)..<index].last {
            $0.speaker != turns[index].speaker && !$0.sentences.isEmpty
        }
        guard let last = turn?.sentences.last, last.asks else { return nil }
        return last
    }

    // ADR 0020 D6
    func reaction(to index: Int) -> SaidReaction {
        for turn in turns[(index + 1)...].prefix(3) where turn.speaker != turns[index].speaker {
            guard let reply = turn.sentences.first(where: { !$0.words.isEmpty }) else { continue }
            return Self.reaction(in: reply)
        }
        return .silent
    }

    private static func reaction(in reply: SaidSentence) -> SaidReaction {
        let opening = reply.words.map(\.text)
        guard let first = opening.first, !SaidLexicon.objections.contains(first),
            !opening.prefix(5).contains("not"), !opening.prefix(4).contains("but")
        else { return .objects }
        if reply.asks { return .silent }
        let approves = SaidLexicon.approving.contains {
            reply.starts($0, at: 0) || reply.starts($0, at: 1)
        }
        if approves || first == "then" || SaidLexicon.approvals.contains(first) {
            return .approves
        }
        return SaidLexicon.assents.contains(first) ? .goesAlong : .silent
    }
}

// ADR 0020 D7
extension SaidCall {
    private enum Reply {
        case nothing
        case answer
        case unknown
        case question
        case steer
    }

    private static let window = 6

    func leavesOpen(_ question: SaidSentence, askedIn index: Int) -> Bool {
        let subject = Set(question.content().map { $0.prefix(4) })
        var hasReply = false
        var isUnknown = false
        for turn in turns[(index + 1)...].prefix(Self.window) {
            let isAsker = turn.speaker == turns[index].speaker
            let reply = Self.reply(turn.sentences)
            if reply == .nothing { continue }
            if isAsker || isUnknown, Self.onlyNods(turn.sentences) { continue }
            hasReply = hasReply || !isAsker
            switch reply {
            case .steer:
                return isUnknown
            case .unknown:
                isUnknown = isUnknown || hasReply
            case .question:
                if isAsker, !isUnknown { return false }
            case .answer, .nothing:
                return isUnknown && isAsker && !Self.takesUp(subject, in: turn.sentences)
            }
        }
        return isUnknown
    }

    private static func onlyNods(_ sentences: [SaidSentence]) -> Bool {
        sentences.allSatisfy { sentence in
            sentence.words.allSatisfy {
                SaidLexicon.noise.contains($0.text) || SaidLexicon.assents.contains($0.text)
            }
        }
    }

    private static func reply(_ sentences: [SaidSentence]) -> Reply {
        var reply = Reply.nothing
        for sentence in sentences {
            let kind = Self.kind(of: sentence)
            if kind == .answer || (kind == .steer && reply != .unknown) { return kind }
            if kind != .nothing, reply != .unknown { reply = kind }
        }
        return reply
    }

    private static func kind(of sentence: SaidSentence) -> Reply {
        if sentence.words.allSatisfy({ SaidLexicon.noise.contains($0.text) }) { return .nothing }
        if sentence.asks { return .question }
        let all = sentence.words.indices
        if let place = sentence.place(of: SaidLexicon.unknown, in: all) {
            let isShort = all.count < 15 && sentence.content(in: 0..<place).count < 2
            return isShort && !guessesAfterAll(sentence) ? .unknown : .answer
        }
        let steers =
            sentence.starts(["let", "us"], at: sentence.lead)
            || sentence.words.prefix(sentence.lead + 1).contains {
                SaidLexicon.steering.contains($0.text)
            }
        return steers ? .steer : .answer
    }

    private static func guessesAfterAll(_ sentence: SaidSentence) -> Bool {
        ["but", "maybe"].contains { turn in
            guard let index = sentence.words.firstIndex(where: { $0.text == turn }) else {
                return false
            }
            let rest = index..<sentence.words.count
            return !sentence.content(in: rest).isEmpty
                && !sentence.holds(SaidLexicon.unknown, in: rest)
        }
    }

    private static func takesUp(_ subject: Set<Substring>, in sentences: [SaidSentence]) -> Bool {
        if sentences.contains(where: { $0.content().contains { subject.contains($0.prefix(4)) } }) {
            return true
        }
        guard let first = sentences.first(where: { !$0.words.isEmpty }) else { return false }
        return SaidLexicon.settlers.contains(first[0])
            || SaidLexicon.referring.contains(first[first.lead])
    }
}
