// ADR 0017 D59
extension TalkClues {
    static func shape(of name: InvitedNames.Found, in sentence: TalkSentence) -> Shape? {
        let lead = sentence.keys.prefix(name.start)
        let rest = sentence.keys.dropFirst(name.stop)
        if let before = lead.last, TalkWords.reports.contains(before) { return nil }
        let isApart = lead.isEmpty || sentence.ends(at: name.start - 1)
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
        _ shape: Shape, after lead: ArraySlice<String>, before rest: ArraySlice<String>
    ) -> Bool {
        switch shape {
        case .trailing:
            let first = lead.first { !TalkWords.openers.contains($0) }
            return first == "who" || first == "who's" || lead.last == "who"
        case .leading:
            return rest.prefix(2).contains { TalkWords.heOrShe.contains($0) }
                && !rest.contains { TalkWords.you.contains($0) }
        case .inside, .handed: return false
        }
    }

    static func isForSomething(_ lead: ArraySlice<String>) -> Bool {
        guard let reason = lead.lastIndex(of: "for") else { return false }
        return TalkWords.hold(lead[..<reason], any: TalkWords.thanks)
            && !lead[reason...].elementsEqual(["for", "that"])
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

    private static func isLeadIn(_ lead: ArraySlice<String>) -> Bool {
        guard let last = lead.last else { return false }
        let before = lead.dropLast()
        if TalkWords.alsoVerbs.contains(last) {
            return before.last.map { TalkWords.beforeNoun.contains($0) } == true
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
