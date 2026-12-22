// ADR 0020 D4
extension SaidSentence {
    func holdsLaterTime(in run: Range<Int>) -> Bool {
        run.contains { namesLaterTime(at: $0, in: run) }
    }

    private func namesLaterTime(at index: Int, in run: Range<Int>) -> Bool {
        let next = self[index + 1]
        let second = self[index + 2]
        let isEvent = SaidLexicon.events.contains(next)
        let isHour = Self.isHour(next) && closes(at: index + 1)
        let isDate = next == "the" && Self.isOrdinal(second) && closes(at: index + 2)
        switch self[index] {
        case "tomorrow", "tonight":
            return true
        case "today":
            return self[index - 1] != "for"
        case "next", "coming":
            return (isEvent && !SaidLexicon.subjects.contains(second))
                || SaidLexicon.lengths.contains(second)
        case "this":
            return SaidLexicon.parts.contains(next)
        case "by":
            let isTheEvent = next == "the" && Self.isDeadline(second)
            return Self.isDeadline(next) || isTheEvent || isHour || isDate
        case "at":
            return isHour
        case "until", "till":
            return isHour || isDate
        case "before", "after":
            return isHour || isDate || namesEvent(at: index + 1)
        case "on":
            return isDate || SaidLexicon.months.contains(next)
        case "for":
            return isDate
        case "in", "within":
            return namesLength(at: index + 1) || (self[index] == "in" && namesPart(at: index + 1))
        case "over":
            return next == "the" && SaidLexicon.parts.contains(second)
        case "end":
            let named = [second, self[index + 3]]
            return next == "of" && named.contains { $0 == "day" || SaidLexicon.events.contains($0) }
        case "first":
            guard next == "thing" else { return false }
            return second.isEmpty || words[index + 1].pauses
                || SaidLexicon.afterFirstThing.contains(second)
        case "soon":
            return self[index - 1] == "as"
        case "once", "when":
            return index > run.lowerBound && ["i", "we"].contains(next)
                && !SaidLexicon.waiting.contains(second)
        case let word:
            return SaidLexicon.days.contains(word)
        }
    }

    private func namesEvent(at index: Int) -> Bool {
        let next = self[index + 1]
        switch self[index] {
        case "this":
            return next.isEmpty || next == "and" || words[index].pauses
                || SaidLexicon.events.contains(next)
        case "i", "we":
            return true
        case "the", "our", "your", "my":
            return SaidLexicon.events.contains(next)
        case let word:
            return SaidLexicon.events.contains(word)
        }
    }

    private func namesLength(at index: Int) -> Bool {
        let amount = self[index]
        let isAmount = !amount.isEmpty && amount.allSatisfy(\.isNumber)
        guard isAmount || SaidLexicon.amounts.contains(amount) else { return false }
        return [self[index + 1], self[index + 2]].contains(where: SaidLexicon.lengths.contains)
    }

    private func namesPart(at index: Int) -> Bool {
        SaidLexicon.months.contains(self[index])
            || (self[index] == "the" && SaidLexicon.dayParts.contains(self[index + 1]))
    }

    private func closes(at index: Int) -> Bool {
        let next = self[index + 1]
        return next.isEmpty || words[index].pauses || SaidLexicon.function.contains(next)
            || SaidLexicon.afterHours.contains(next)
    }

    private static func isDeadline(_ word: String) -> Bool {
        word == "end" || SaidLexicon.events.contains(word)
    }

    private static func isHour(_ word: String) -> Bool {
        guard word.first?.isNumber == true else { return SaidLexicon.hours.contains(word) }
        let rest = String(word.drop(while: { "0123456789:.".contains($0) }))
        return rest.isEmpty || SaidLexicon.halves.contains(rest)
    }

    private static func isOrdinal(_ word: String) -> Bool {
        guard word.first?.isNumber == true else {
            return word.split(separator: "-").last.map { SaidLexicon.ordinals.contains(String($0)) }
                ?? false
        }
        return SaidLexicon.ordinalEndings.contains(String(word.drop(while: \.isNumber)))
    }
}
