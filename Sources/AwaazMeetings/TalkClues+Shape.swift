// ADR 0017 D59
extension TalkClues {
    static func shape(of name: InvitedNames.Found, in sentence: TalkSentence) -> Shape? {
        var lead = sentence.keys.prefix(name.start)
        while let last = lead.last, TalkWords.fillers.contains(last) { lead.removeLast() }
        let rest = sentence.keys.dropFirst(name.stop)
        if isReport(lead, in: sentence) || isRole(lead) { return nil }
        let isLeft =
            lead.allSatisfy { TalkWords.openers.contains($0) }
            || TalkWords.hold(lead, any: TalkWords.handoffs, endingWithin: 0)
        let isApart =
            lead.isEmpty
            || (sentence.ends(at: name.start - 1) && (lead.count == name.start || isLeft))
        let isClosed = sentence.ends(at: name.stop - 1)
        let isGreeted =
            lead.last.map { TalkWords.greetings.contains($0) } == true
            || TalkWords.hold(lead, any: TalkWords.thanks, endingWithin: 0)
        if name.isWord {
            let isCapital = sentence.words[name.start].isCapital
            guard isCapital, isClosed, isApart || isGreeted else { return nil }
        }
        guard let after = rest.first else {
            guard !lead.isEmpty else { return nil }
            return isApart || isGreeted || isLeadIn(lead) ? .trailing : nil
        }
        if lead.allSatisfy({ TalkWords.openers.contains($0) }) {
            let isToYou = rest.contains { TalkWords.you.contains($0) }
            if isClosed {
                let isAbout =
                    sentence.isQuestion
                    ? sentence.isTagged(after: name.stop - 1)
                        || (sentence.tag != nil && TalkWords.goingOn.contains(after))
                        || isAside(name.stop, in: sentence)
                    : TalkWords.others.contains(after)
                let isListed = after == "and" || after == "or"
                return isAbout || isListed || (name.isWord && !isToYou) ? nil : .leading
            }
            let isNear = rest.prefix(4).contains { TalkWords.you.contains($0) }
            let isTurned =
                TalkWords.helpers.contains(after)
                && rest.dropFirst().first.map { TalkWords.subjects.contains($0) } == true
            let isAsked =
                ((TalkWords.asks.contains(after) || isTurned) && isNear)
                || (TalkWords.wonders.contains(after) && (sentence.isQuestion || isNear))
            return isAsked ? .leading : nil
        }
        if isClosed, isApart || isGreeted || isLeadIn(lead) {
            return TalkWords.goingOn.contains(after) ? nil : .inside
        }
        return isGreeted && (after == "for" || after == "that") ? .inside : nil
    }

    static func isListed(
        _ name: InvitedNames.Found, among found: [InvitedNames.Found], in sentence: TalkSentence
    ) -> Bool {
        let joins = { (index: Int) in
            sentence.key(at: index) == "and" || sentence.key(at: index) == "or"
        }
        return found.contains { other in
            other.start == name.stop || other.stop == name.start
                || (other.start == name.stop + 1 && joins(name.stop))
                || (other.stop == name.start - 1 && joins(other.stop))
        }
    }

    static func isHanded(_ name: InvitedNames.Found, in sentence: TalkSentence) -> Bool {
        let rest = sentence.keys.dropFirst(name.stop)
        guard !name.isWord, sentence.ends(at: name.stop - 1),
            !TalkWords.hold(rest, any: TalkWords.away)
        else { return false }
        let lead = sentence.keys.prefix(name.start)
        return TalkWords.turns.contains { phrase in
            lead.suffix(phrase.count).elementsEqual(phrase)
                && lead.dropLast(phrase.count).allSatisfy { TalkWords.openers.contains($0) }
        }
    }

    // ADR 0017 D70
    static func isGuess(
        _ name: InvitedNames.Found, _ shape: Shape, in sentence: TalkSentence, isAlone: Bool
    ) -> Bool {
        let lead = sentence.keys.prefix(name.start)
        let rest = sentence.keys.dropFirst(name.stop)
        if !isAlone, !sentence.isQuestion, TalkWords.hold(lead, any: TalkWords.handoffs),
            !lead.contains(where: { TalkWords.you.contains($0) })
        {
            return true
        }
        switch shape {
        case .trailing:
            let first = lead.first { !TalkWords.openers.contains($0) }
            return (first.map { TalkWords.whom.contains($0) } ?? sentence.isQuestion)
                || lead.last.map { TalkWords.whom.contains($0) } == true
                || (name.isWord && first.map { TalkWords.whereOrWhen.contains($0) } == true)
        case .leading:
            return isAlone && rest.contains { TalkWords.heOrShe.contains($0) }
                && !rest.contains { TalkWords.you.contains($0) }
        case .inside, .handed: return false
        }
    }

    // ADR 0017 D70
    static func isForSomething(_ keys: [String]) -> Bool {
        guard let start = keys.firstIndex(of: "for"),
            TalkWords.hold(keys[..<start], any: TalkWords.thanks, endingWithin: 2)
        else { return false }
        let reason = keys[(start + 1)...]
        let first = reason.prefix(3).first { $0.hasSuffix("ing") || TalkWords.told.contains($0) }
        return !TalkWords.toldThat.contains { reason.elementsEqual($0) }
            && first.map { TalkWords.told.contains($0) } != true
    }

    // ADR 0017 D70
    static func isGoodbye(_ sentence: TalkSentence) -> Bool {
        let keys = sentence.keys
        return keys.indices.contains { index in
            let start = TalkWords.opening(keys, from: index)
            return sentence.ends(at: index - 1)
                && TalkWords.goodbyes.contains { phrase in
                    let stop = start + phrase.count
                    return keys[start...].starts(with: phrase) && sentence.key(at: stop) != "of"
                        && !(start..<stop - 1).contains { sentence.ends(at: $0) }
                }
        }
    }

    // ADR 0017 D70
    static func speaks(at index: Int, in sentence: TalkSentence) -> Bool {
        guard !sentence.ends(at: index - 1), let word = sentence.key(at: index),
            word == "here" || word == "speaking",
            !sentence.keys.dropFirst(index + 1).contains("here")
        else { return false }
        guard !sentence.ends(at: index) else { return true }
        let from = sentence.clause(from: index + 1)
        return from.count <= longestPlace
            && from.first.map { TalkWords.afterHere.contains($0) } == true
            && !from.contains { TalkWords.helpers.contains($0) }
    }

    // ADR 0017 D70
    static func isSomeone(
        at index: Int, among found: [InvitedNames.Found], in sentence: TalkSentence
    ) -> Bool {
        guard sentence.words.indices.contains(index) else { return false }
        let word = sentence.words[index]
        return found.contains { $0.start == index }
            || (word.isCapital && word.key != "i" && !word.key.hasPrefix("i'"))
    }

    static func greets(_ lead: some Collection<String>) -> Bool {
        lead.contains { TalkWords.greetings.contains($0) }
    }

    static func credits(_ lead: some Collection<String>, _ isWord: Bool) -> Bool {
        guard lead.count <= longestLead else { return false }
        return TalkWords.hold(lead, any: TalkWords.thanks)
            || TalkWords.hold(lead, any: TalkWords.credit, endingWithin: 2)
            || (!isWord && TalkWords.hold(lead, any: TalkWords.assent, endingWithin: 2))
    }

    private static func isReport(
        _ lead: ArraySlice<String>, in sentence: TalkSentence
    ) -> Bool {
        guard let last = lead.last, TalkWords.reports.contains(last) else { return false }
        return !(sentence.isQuestion && lead.dropLast().last == "you")
    }

    private static func isRole(_ lead: ArraySlice<String>) -> Bool {
        guard let last = lead.last, TalkWords.roles.contains(last) else { return false }
        return lead.dropLast().suffix(2).contains { TalkWords.whoseRole.contains($0) }
    }

    private static func isAside(_ start: Int, in sentence: TalkSentence) -> Bool {
        guard let word = sentence.key(at: start), let tag = sentence.tag else { return false }
        return (TalkWords.ours.contains(word) || TalkWords.articles.contains(word))
            && start + sentence.clause(from: start).count < tag
    }

    private static func isLeadIn(_ lead: ArraySlice<String>) -> Bool {
        guard let last = lead.last else { return false }
        let before = lead.dropLast()
        if TalkWords.alsoVerbs.contains(last) {
            return before.last.map { TalkWords.beforeNoun.contains($0) } == true
        }
        if last == "think", !before.contains(where: { TalkWords.wonders.contains($0) }) {
            return false
        }
        return TalkWords.beforeName.contains(last)
            && !(last == "it" && isWhoItIs(before, within: 1))
            && !(last == "one" && isWhoItIs(before, within: 3))
    }

    private static func isWhoItIs(_ before: ArraySlice<String>, within reach: Int) -> Bool {
        guard
            let verb = before.suffix(reach).lastIndex(where: { TalkWords.being.contains($0) })
        else { return false }
        return before[..<verb].last.map { TalkWords.wonders.contains($0) } != true
    }
}
