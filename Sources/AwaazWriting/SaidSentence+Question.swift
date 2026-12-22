// ADR 0020 D7
extension SaidSentence {
    var asksOpenly: Bool {
        guard asks, !isLong, !SaidLexicon.tags.contains(self[words.count - 1]) else { return false }
        var opening = lead
        if ["do", "does", "did"].contains(self[lead]), self[lead + 2] == "know",
            ["you", "we", "anyone", "anybody", "they"].contains(self[lead + 1])
        {
            opening += 3
            if ["if", "whether"].contains(self[opening]) { return hasSubstance(after: opening) }
        }
        guard let subject = subject(ofQuestionAt: opening), self[subject] != "not",
            self[subject + 1] != "not", !holds(["you"], in: opening..<words.count)
        else { return false }
        if ["we", "i"].contains(self[subject]), !hasSubstance(after: subject + 1),
            SaidLexicon.talking.contains(self[subject + 1])
                || ["see", "hear"].contains(self[subject + 1])
        {
            return false
        }
        return hasSubstance(after: opening)
    }

    private func subject(ofQuestionAt opening: Int) -> Int? {
        if SaidLexicon.inverted.contains(self[opening]) { return opening + 1 }
        guard SaidLexicon.asking.contains(self[opening]) else { return nil }
        let near = min(opening + 5, words.count)
        let isInverted = { (index: Int) in
            self[index] == "'s" || SaidLexicon.inverted.contains(self[index])
        }
        let auxiliary = (opening + 1..<near).first(where: isInverted) ?? near
        guard SaidLexicon.askingWhat.contains(self[opening]) else {
            return isInverted(auxiliary) ? auxiliary + 1 : nil
        }
        if ["cares", "knows", "else"].contains(self[opening + 1]) { return nil }
        return isInverted(auxiliary) || auxiliary > opening + 1 ? auxiliary + 1 : nil
    }

    private func hasSubstance(after index: Int) -> Bool {
        index + 1 < words.count && content(in: index + 1..<words.count).count > 1
    }
}
