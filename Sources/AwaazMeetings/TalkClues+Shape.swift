// ADR 0017 D59
extension TalkClues {
    static func shape(of name: InvitedNames.Found, in sentence: TalkSentence) -> Shape? {
        let lead = sentence.keys.prefix(name.start)
        let rest = sentence.keys.dropFirst(name.stop)
        if let before = lead.last, TalkWords.reports.contains(before) { return nil }
        let isApart = lead.isEmpty || sentence.ends(at: name.start - 1)
        let isClosed = sentence.ends(at: name.stop - 1)
        let isGreeted =
            lead.last.map { TalkWords.thanks.contains($0) || TalkWords.greetings.contains($0) }
            == true || lead.suffix(2).elementsEqual(["thank", "you"])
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
                let isAbout = TalkWords.others.contains(after) && !sentence.isQuestion
                let isListed = after == "and" || after == "or"
                return isAbout || isListed || (name.isWord && !isToYou) ? nil : .leading
            }
            let isNear = rest.prefix(4).contains { TalkWords.you.contains($0) }
            let isAsked =
                (TalkWords.asks.contains(after) && isNear)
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
        guard !name.isWord, sentence.ends(at: name.stop - 1) else { return false }
        let lead = sentence.keys.prefix(name.start)
        return TalkWords.turns.contains { phrase in
            lead.suffix(phrase.count).elementsEqual(phrase)
                && lead.dropLast(phrase.count).allSatisfy { TalkWords.openers.contains($0) }
        }
    }

    static func greets(_ lead: some Collection<String>) -> Bool {
        lead.contains { TalkWords.greetings.contains($0) }
    }

    static func credits(_ lead: some Collection<String>, _ isWord: Bool) -> Bool {
        guard lead.count <= longestLead else { return false }
        return lead.contains { TalkWords.thanks.contains($0) }
            || TalkWords.hold(lead, any: TalkWords.credit, endingWithin: 2)
            || (!isWord && TalkWords.hold(lead, any: TalkWords.assent, endingWithin: 2))
    }

    private static func isLeadIn(_ lead: ArraySlice<String>) -> Bool {
        lead.last.map { TalkWords.beforeName.contains($0) } == true
    }
}
