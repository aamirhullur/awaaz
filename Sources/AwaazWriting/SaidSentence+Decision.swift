// ADR 0020 D5
extension SaidSentence {
    func decision(
        after before: SaidSentence?, reaction: SaidReaction, answersQuestion: Bool
    ) -> Int? {
        guard !asks, !isLong, !holds(SaidLexicon.hedges), !holds(SaidLexicon.recapping),
            !holds(SaidLexicon.supposing), !recallsPastSpan
        else { return nil }
        let ours = words.indices.dropLast(2).filter {
            ["we", "i"].contains(self[$0]) && headsClause(at: $0)
        }
        var scores = ours.contains(where: hasSettled) ? [5] : []
        if givesVerdict { scores.append(5) }
        if let before, before.isOneWordYes, isPlan { scores.append(4) }
        guard reaction != .objects else { return scores.max() }
        scores += ours.compactMap { plan(at: $0, reaction) }.map { $0 + reaction.rawValue }
        if isJointChoice(reaction, answersQuestion: answersQuestion) {
            scores.append(3 + reaction.rawValue)
        }
        if concludesWithDate { scores.append(4 + reaction.rawValue) }
        return scores.max()
    }

    private var recallsPastSpan: Bool {
        words.indices.contains {
            ["last", "previous"].contains(self[$0]) && SaidLexicon.spans.contains(self[$0 + 1])
        }
    }

    private var givesVerdict: Bool {
        guard content().count > 2, !holds(SaidLexicon.negations) else { return false }
        return SaidLexicon.verdicts.contains { verdict in
            words.indices.contains { index in
                let end = index + verdict.count
                guard starts(verdict, at: index) else { return false }
                let opens =
                    index <= lead || words[index - 1].pauses
                    || ["and", "so"].contains(self[index - 1])
                return opens && (words[end - 1].pauses || ["", "that"].contains(self[end]))
            }
        }
    }

    private var isOneWordYes: Bool {
        words.count == 1 && SaidLexicon.settled.contains(self[0])
    }

    private var isPlan: Bool {
        words.count > 3 && !holds(SaidLexicon.statingFacts)
    }

    private var tellsPast: Bool {
        words.contains { SaidLexicon.past.contains($0.text) || $0.text.hasSuffix("ed") }
    }

    private func hasSettled(at start: Int) -> Bool {
        guard self[start - 1] != "then" else { return false }
        let index = words.indices.dropFirst(start + 1).first {
            !SaidLexicon.settling.contains(self[$0])
        }
        guard let index, SaidLexicon.deciding.contains(self[index]),
            SaidLexicon.settledOn.contains(self[index + 1])
        else { return false }
        let object = self[index + 2]
        if self[index + 1] == "that", ["on", "in", "at", ""].contains(object) { return false }
        if SaidLexicon.asking.contains(object) || SaidLexicon.saying.contains(object)
            || ["you", "i"].contains(object)
        {
            return false
        }
        return index + 2 < words.count
            && !content(in: index + 2..<phraseEnd(from: index + 1)).isEmpty
    }

    private func plan(at start: Int, _ reaction: SaidReaction) -> Int? {
        guard self[start] == "we" else { return nil }
        let concludes = start == lead && self.concludes
        let auxiliary = self[start + 1]
        var index = ["will", "are"].contains(auxiliary) ? start + 2 : start + 1
        let isDenied = self[index] == "not"
        if isDenied { index += 1 }
        if ["go", "going", "stick", "sticking"].contains(self[index]), self[index + 1] == "with" {
            let isSaid = index > start + 1 || concludes
            return isSaid && !content(from: index + 2).isEmpty ? 4 : nil
        }
        let isGoingTo = auxiliary == "are" && starts(["going", "to"], at: index)
        if isGoingTo { index += 2 }
        var verb = self[index]
        if auxiliary == "are", !isGoingTo {
            guard verb.hasSuffix("ing") else { return nil }
            verb = Self.plainForm(of: verb)
        }
        guard !SaidLexicon.idle.contains(verb), content(from: index).count > 1 else { return nil }
        if isDenied { return isGoingTo ? 3 : nil }
        guard concludes, reaction == .approves else { return nil }
        if ["will", "are"].contains(auxiliary) { return self[start - 1] == "so" ? 3 : nil }
        return self[start - 1] == "then" && !tellsPast ? 3 : nil
    }

    private func isJointChoice(_ reaction: SaidReaction, answersQuestion: Bool) -> Bool {
        guard starts(["let", "us"], at: lead) else { return false }
        let index =
            words.indices.dropFirst(lead + 2).first {
                self[$0] == "go" || (self[$0] != "not" && !SaidLexicon.adverbs.contains(self[$0]))
            } ?? words.count
        let verb = self[index]
        let next = self[index + 1]
        let named = content(from: index + 1).count
        guard named > 0 else { return false }
        let chooses =
            (["go", "stick"].contains(verb) && next == "with")
            || (SaidLexicon.choosing.contains(verb) && !SaidLexicon.joiningVerbs.contains(next))
        if chooses, concludes || agrees || reaction == .goesAlong || reaction == .approves {
            return true
        }
        if verb == "do", agrees, answersQuestion { return true }
        return !SaidLexicon.idle.contains(verb) && named > 1 && reaction == .approves
    }

    private var concludesWithDate: Bool {
        self[lead - 1] == "then" && !["and", "but"].contains(self[lead - 2])
            && ["the", "our"].contains(self[lead]) && !tellsPast
            && holdsLaterTime(in: lead..<words.count)
    }

    private func content(from index: Int) -> [String] {
        index < words.count ? content(in: index..<words.count) : []
    }
}
