// ADR 0020 D3
extension SaidSentence {
    private enum Offer {
        case will
        case can
        case letMe
        case then
    }

    private struct Evidence {
        let time: Bool
        let now: Bool
        let things: Int
        let reportsBack: Bool
        let worksOn: Bool
        let sends: Bool
        let gives: Bool
        let contacts: Bool
        let isAwaited: Bool

        var score: Int {
            var score = time ? 3 : 0
            if reportsBack { score += 2 }
            if worksOn { score += 2 }
            if sends { score += 2 } else if gives, time || things > 0 { score += 1 }
            if contacts { score += 1 }
            if things > 1 { score += 1 }
            return score
        }

        var isEnough: Bool {
            time || reportsBack || sends || worksOn || (things > 1 && isAwaited)
        }
    }

    var requestsSomething: Bool {
        SaidLexicon.requests.contains(self[lead]) || holds(["need"])
    }

    func promise(isRequested: Bool, inTake isTake: Bool) -> Int? {
        guard !asks, !isLong, !holds(SaidLexicon.supposing) else { return nil }
        return words.indices.dropLast(2).compactMap {
            promise(at: $0, isRequested: isRequested, inTake: isTake)
        }.max()
    }

    private func promise(at start: Int, isRequested: Bool, inTake isTake: Bool) -> Int? {
        guard let (offer, opening) = offerMade(at: start), headsClause(at: start),
            let (index, verb, isJust) = mainVerb(from: opening)
        else { return nil }
        let end =
            words.indices.dropFirst(index + 1).first {
                SaidLexicon.conditions.contains(self[$0])
            } ?? words.count
        guard index + 1 < end, verb.count > 1 else { return nil }
        let evidence = evidenceFound(
            verb, in: index..<end, said: start, isJust: isJust,
            isAwaited: isRequested || isTake)
        let isConditional = ["if", "unless"].contains(self[end]) || self[lead] == "if"
        guard fits(offer, verb, evidence, isJust: isJust, isConditional: isConditional),
            counts(verb, at: index..<end, evidence),
            self[start] != "we" || isToYou(offer, in: index..<end, evidence, inTake: isTake)
        else { return nil }
        let score = evidence.score + (isRequested ? 1 : 0) + (isTake ? 1 : 0)
        return score > 1 && evidence.isEnough ? score : nil
    }

    private func offerMade(at start: Int) -> (Offer, Int)? {
        let next = start + 1
        if starts(["let", "me"], at: start) { return (.letMe, next + 1) }
        let isMine = self[start] == "i"
        guard isMine || self[start] == "we" else { return nil }
        if ["will", "shall"].contains(self[next]) { return (.will, next + 1) }
        if ["am", "are"].contains(self[next]), starts(["going", "to"], at: next + 1) {
            return (.will, next + 3)
        }
        if starts(["promise", "to"], at: next) { return (.will, next + 2) }
        if self[next] == "can" { return (.can, next + 1) }
        return isMine && self[start - 1] == "then" ? (.then, next) : nil
    }

    private func mainVerb(from opening: Int) -> (index: Int, verb: String, isJust: Bool)? {
        var index = opening
        var isJust = false
        while SaidLexicon.adverbs.contains(self[index]) {
            if starts(["go", "ahead", "and"], at: index) {
                index += 3
                continue
            }
            if self[index] == "go", self[index + 1] != "and" { break }
            isJust = isJust || self[index] == "just"
            index += 1
        }
        guard !SaidLexicon.hedges.contains(self[index]),
            !SaidLexicon.negations.contains(self[index])
        else { return nil }
        if self[index] == "try", ["to", "and"].contains(self[index + 1]) { index += 2 }
        if self[index] == "be", self[index + 1].hasSuffix("ing"), self[index + 1].count > 5 {
            return (index + 1, Self.plainForm(of: self[index + 1]), isJust)
        }
        return (index, self[index], isJust)
    }

    private func evidenceFound(
        _ verb: String, in run: Range<Int>, said start: Int, isJust: Bool, isAwaited: Bool
    ) -> Evidence {
        let after = (run.lowerBound + 1)..<run.upperBound
        let time =
            holdsLaterTime(in: after)
            || (start > lead && holdsLaterTime(in: lead..<start))
        let things = content(in: after).filter { !SaidLexicon.times.contains($0) }.count
        let worksOn = SaidLexicon.workingOn.contains { phrase in
            verb == phrase[0] && words[after].prefix(3).contains { $0.text == phrase[1] }
        }
        let sends = passesOn(SaidLexicon.sending, in: run)
        let object = words[run.lowerBound + 1]
        return Evidence(
            time: time, now: isJust || isAtOnce(in: 0..<start) || isAtOnce(in: after),
            things: things, reportsBack: holds(SaidLexicon.reportingBack, in: run),
            worksOn: worksOn && (things > 0 || time), sends: sends,
            gives: sends || passesOn(SaidLexicon.giving, in: run),
            contacts: SaidLexicon.contacting.contains(verb)
                && (object.isCapitalized || SaidLexicon.owners.contains(object.text)),
            isAwaited: isAwaited)
    }

    private func fits(
        _ offer: Offer, _ verb: String, _ evidence: Evidence, isJust: Bool, isConditional: Bool
    ) -> Bool {
        if offer == .then, SaidLexicon.past.contains(verb) || verb.hasSuffix("ed") { return false }
        if offer == .can, isJust { return false }
        if evidence.time { return true }
        if evidence.reportsBack, evidence.things == 0 { return false }
        return offer == .will && !evidence.now && !isConditional
    }

    private func counts(_ verb: String, at run: Range<Int>, _ evidence: Evidence) -> Bool {
        if verb == "have" {
            return evidence.time
                && (holds(SaidLexicon.ready, in: run) || holds([["with", "you"]], in: run))
        }
        if SaidLexicon.states.contains(verb) {
            return (verb == "get" && evidence.gives) || (evidence.reportsBack && !evidence.now)
        }
        guard SaidLexicon.talking.contains(verb) else {
            return !SaidLexicon.function.contains(verb)
        }
        if evidence.reportsBack || evidence.sends || evidence.worksOn { return true }
        if evidence.contacts, evidence.time || evidence.isAwaited { return true }
        let object = words[(run.lowerBound + 1)...].prefix(2).map(\.text)
        return evidence.time && SaidLexicon.working.contains(verb)
            && (evidence.things > 0 || object.contains(where: SaidLexicon.pronouns.contains))
    }

    private func isToYou(
        _ offer: Offer, in run: Range<Int>, _ evidence: Evidence, inTake isTake: Bool
    ) -> Bool {
        if offer == .can, !evidence.sends { return false }
        if isTake, evidence.time, evidence.things > 0 { return true }
        return holds(["you"], in: run) && (evidence.gives || evidence.time)
    }

    private func passesOn(_ verbs: Set<String>, in run: Range<Int>) -> Bool {
        run.contains { index in
            guard verbs.contains(self[index]), index + 1 < run.upperBound else { return false }
            if SaidLexicon.people.contains(self[index + 1]) { return true }
            return (index + 1..<run.upperBound - 1).prefix(8).contains {
                ["to", "with"].contains(self[$0])
                    && (words[$0 + 1].isCapitalized || SaidLexicon.owners.contains(self[$0 + 1])
                        || SaidLexicon.people.contains(self[$0 + 1]))
            }
        }
    }

    private func isAtOnce(in run: Range<Int>) -> Bool {
        run.contains { index in
            if SaidLexicon.now.contains(self[index]) { return true }
            guard ["in", "for"].contains(self[index]) else { return false }
            return holds(SaidLexicon.moments, in: index + 1..<min(index + 5, run.upperBound))
        }
    }
}
