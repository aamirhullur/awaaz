import AwaazCore

// ADR 0008 D148
struct SpokenList {
    let isBulleted: Bool
    let items: [Range<Int>]
    var headings: [Int: Range<Int>] = [:]
    let lead: Int
    let end: Int
}

// ADR 0008 D148
struct SpokenListReader {
    private typealias Words = SpokenListWords

    struct Place {
        let index: String.Index
        let offset: Int
    }

    struct Word {
        let start: Place
        let end: Place
        let key: String
        let contraction: String?
        let mark: Character?
        let markStart: Place
        let markEnd: Place
        let isPlain: Bool
        let isShortened: Bool
        let isCapitalized: Bool
        let isHeard: Bool
        let hasBreakBefore: Bool

        var endsSentence: Bool { mark.map(SpokenCleanup.Atom.sentenceEnds.contains) ?? false }
        var pauses: Bool { mark.map(SpokenListReader.pauses.contains) ?? false }
    }

    private enum Kind {
        case cardinal
        case ordinal
        case bullet
    }

    private enum Trust {
        case sure
        case fair
        case weak
    }

    private struct Marker {
        let kind: Kind
        let value: Int
        let index: Int
        var start: Int
        let content: Int
        let trust: Trust
        var noun: String?
        var needsThree = false
        var heading: Int?

        var isSure: Bool { trust == .sure }
        var saysNumber: Bool { noun == "number" }
        var entry: String? { saysNumber ? nil : noun }
    }

    private static let pauses: Set<Character> = [".", ",", ":", ";"]
    private static let digits: ClosedRange<Character> = "0"..."9"

    let words: [Word]

    init(_ text: ShapedText) {
        // ADR 0008 D150
        let written = text.spans.filter { span in
            switch span.origin {
            case .matcher, .replacement, .snippet: true
            case .heard, .command, .cleanup: false
            }
        }.map(\.range)
        let source = text.text
        var words: [Word] = []
        for atom in SpokenCleanup.Atom.all(in: source) {
            let start = Place(index: atom.text.startIndex, offset: atom.range.lowerBound)
            let end = Place(index: atom.text.endIndex, offset: atom.range.upperBound)
            var mark: Character?
            var markStart = end
            var markEnd = end
            if let found = atom.mark(SpokenCleanup.Atom.anyMarks), let character = found.text.first,
                !written.contains(where: { $0.contains(found.offset) })
            {
                mark = character
                markStart = Place(index: found.text.startIndex, offset: found.offset)
                markEnd = Place(
                    index: source.index(after: found.text.startIndex), offset: found.offset + 1)
            }
            var hasBreak = false
            if let last = words.last {
                let gap = last.end.offset..<start.offset
                hasBreak =
                    source[last.end.index..<start.index].contains(where: \.isNewline)
                    && !written.contains { $0.overlaps(gap) }
            }
            let said = source[start.index..<markStart.index]
            words.append(
                Word(
                    start: start, end: end, key: atom.key, contraction: Self.contraction(said),
                    mark: mark, markStart: markStart, markEnd: markEnd,
                    isPlain: said.lowercased() == atom.key,
                    isShortened: atom.key.count < 2 || said.contains(".")
                        || Words.titles.contains(atom.key),
                    isCapitalized: atom.isCapitalized,
                    isHeard: !written.contains { $0.overlaps(atom.range) }, hasBreakBefore: hasBreak
                ))
        }
        self.words = words
    }

    private static func contraction(_ said: Substring) -> String? {
        let word = said.lowercased().drop { !$0.isLetter && !$0.isNumber }
        guard let mark = word.firstIndex(where: { $0 == "'" || $0 == "\u{2019}" }),
            word[mark...].contains(where: \.isLetter)
        else { return nil }
        return String(word[..<mark])
    }

    func list() -> SpokenList? {
        var numbered = phrasedMarkers()
        if numbered.isEmpty { numbered = numberedMarkers() }
        if numbered.isEmpty { numbered = sequencedMarkers() }
        if numbered.isEmpty { numbered = numberedMarkers(anywhere: true) }
        let markers = numbered.isEmpty ? bulletMarkers() : numbered
        guard let first = markers.first, let last = markers.last else { return pointedList() }
        let earlier = zip(markers, markers.dropFirst()).map {
            $0.content..<($1.heading ?? $1.start)
        }
        var headings: [Int: Range<Int>] = [:]
        for (number, marker) in markers.enumerated() {
            if let heading = marker.heading { headings[number] = heading..<marker.start }
        }
        let end = listEnd(from: last.content, after: earlier)
        let items = earlier + [last.content..<end]
        guard items.allSatisfy(saysSomething) else { return nil }
        if !numbered.isEmpty, let asked = trigger(), asked.content == first.start {
            return SpokenList(
                isBulleted: asked.isBulleted, items: items, headings: headings, lead: asked.start,
                end: end)
        }
        return SpokenList(
            isBulleted: numbered.isEmpty, items: items, headings: headings, lead: first.start,
            end: end)
    }

    // ADR 0008 D153
    private func joined(at index: Int, after floor: Int) -> Int {
        var start = index
        while start > floor, words[start - 1].isHeard, !words[start].hasBreakBefore {
            let last = words[start - 1]
            let isLate = Words.late.contains(last.key)
            if isLate || Words.joiners.contains(last.key),
                last.mark == nil || last.mark == "," || (isLate && last.pauses)
            {
                start -= 1
            } else if start - 4 >= floor, matches(Words.notLeast, at: start - 4) {
                start -= 4
            } else {
                break
            }
        }
        while start < index, !opensClause(start), words[start].key != "and",
            !matches(Words.notLeast, at: start),
            words[start].mark != nil || !Words.joiners.contains(words[start].key)
        {
            start += 1
        }
        return start
    }

    private func settled(_ markers: [Marker]) -> [Marker] {
        var markers = markers
        for place in markers.indices.dropFirst() where markers[place].heading == nil {
            markers[place].start = joined(
                at: markers[place].index, after: markers[place - 1].content)
        }
        return markers
    }

    private func ended(_ markers: [Marker]) -> [Marker] {
        guard let first = markers.first, let last = markers.last else { return [] }
        let isRunning = !markers.dropFirst().allSatisfy { opensSentence($0.start) }
        let closer = (last.content + 1..<words.count).dropLast().first { index in
            guard Words.closers.contains(words[index].key), words[index].isHeard,
                words[index].pauses || (words[index].mark == nil && words[index].key != "last")
            else { return false }
            let start = openerStart(before: index)
            return opensSentence(start) || (isRunning && opensClause(start))
        }
        guard let closer else { return settled(markers) }
        return settled(
            markers + [
                Marker(
                    kind: last.kind, value: last.value + 1, index: closer,
                    start: openerStart(before: closer), content: closer + 1, trust: .sure,
                    noun: first.noun)
            ])
    }

    // ADR 0008 D149
    private func phrasedMarkers() -> [Marker] {
        var markers: [Marker] = []
        var isLed = false
        for index in words.indices {
            guard var marker = phrasedMarker(at: index) else { continue }
            let last = markers.last
            let opens =
                opensClause(marker.start)
                || last.map { opensClause(joined(at: index, after: $0.content)) } ?? false
            let isNamed = last == nil ? isIntroduced(marker.start) : isLed
            guard !isOwned(marker, isLater: last != nil) else { continue }
            let isNext = marker.value == (last?.value ?? 0) + 1
            if runsOn(marker, isLater: last != nil, isLed: isNamed, opens: opens) {
                if last != nil, isNext { return [] }
                continue
            }
            if isNext {
                isLed = isNamed
            } else if let last, marker.value == 1, last.value > 1,
                sectionStart(before: marker.start) > last.content
            {
                marker.heading = sectionStart(before: marker.start)
            } else if last != nil, opens || marker.value == 1 {
                return []
            } else {
                continue
            }
            markers.append(marker)
        }
        guard markers.count > 1, let last = markers.last, last.value > 1 else { return [] }
        markers = settled(markers)
        return countsItems(markers, isLed: isLed) ? ended(markers) : []
    }

    private func phrasedMarker(at index: Int) -> Marker? {
        guard words[index].key == "number", let spoken = number(at: index) else { return nil }
        let last = words[spoken.last]
        guard !key(spoken.last + 1).isEmpty, !last.hasBreakBefore, last.mark == nil || last.pauses
        else { return nil }
        return Marker(
            kind: .cardinal, value: spoken.value, index: index, start: openerStart(before: index),
            content: spoken.last + 1, trust: .sure, noun: "number")
    }

    private func countsItems(_ markers: [Marker], isLed: Bool) -> Bool {
        let first = markers[0]
        let opens = markers.map { opensClause($0.start) }
        let isPaused = words[first.content - 1].pauses
        guard !zip(markers, markers.dropFirst()).contains(where: { $0.content == $1.start }),
            opens.contains(true) || Set(markers.map { key($0.start - 1) }).count > 1,
            markers.contains(where: { words[$0.content - 1].pauses })
                || Set(markers.map { key($0.content) }).count > 1
                || Words.object.contains(key(first.content)) || key(first.content) == "to"
                || opensItem(first.content)
        else { return false }
        return opens[0] || (isPaused && opens.contains(true)) || isLed
            || isCut(at: first, itemCount: markers.count)
    }

    private func isOwned(_ marker: Marker, isLater: Bool) -> Bool {
        guard !opensClause(marker.start) else { return false }
        let before = marker.start - 1
        let last = key(before)
        if isLater
            ? Words.articles.contains(last)
            : Words.determiners.contains(last) && !Words.pointing.contains(last)
        {
            return true
        }
        if words[before].contraction.map(Words.people.contains) ?? false
            || (Words.being.contains(last) && Words.people.contains(key(before - 1)))
            || (!words[marker.content - 1].pauses && Words.giving.contains(last))
            || ["and", "or", "but"].contains(key(marker.content))
        {
            return true
        }
        guard isLater else { return false }
        let isVerb = Words.verbs.contains(last) || Words.nounVerbs.contains(last) || isPast(last)
        return Words.holding.contains(last)
            || (isVerb && opensClause(openerStart(before: before)))
    }

    private func runsOn(_ marker: Marker, isLater: Bool, isLed: Bool, opens: Bool) -> Bool {
        let word = key(marker.content)
        let next = key(marker.content + 1)
        if ["or", "plus", "minus"].contains(word), Words.unsure.contains(next) || next == "number" {
            return true
        }
        guard !words[marker.content - 1].pauses else { return false }
        if Words.goingOn.contains(word) {
            let end = sentenceEnd(from: marker.content, to: words.count)
            return !Words.people.contains(next) && !Words.subjects.contains(next)
                && words[end - 1].mark != "?"
        }
        if !isLater, !isLed, !opens, Words.conditions.contains(word) { return true }
        if word == "to" {
            return !asksForSomething(at: marker.content + 1, after: .cardinal)
                && (!isLed || Words.determiners.contains(next))
        }
        return Words.linking.contains(word)
            || (isLater ? word == "of" : word != "plus" && Words.prepositions.contains(word))
            || (!isLed && isPast(word))
    }

    private func isCut(at marker: Marker, itemCount: Int) -> Bool {
        let index = marker.content
        let lead = sentence(before: marker.start)
        guard !Words.tails.contains(key(index)),
            !Words.determiners.contains(key(index)) || !Words.degrees.contains(key(index + 1))
        else { return false }
        guard let first = lead.first, let last = lead.last else { return true }
        guard !Words.giving.contains(last), first != last || !Words.helpers.contains(last) else {
            return false
        }
        if opensItem(index) || greets(lead) || (max(lead.count, itemCount) > 2 && isTitle(lead))
            || Words.fillers.isSuperset(of: lead)
        {
            return true
        }
        if words[index - 1].pauses, Words.reaching.contains(last) { return false }
        if lead.count > 1, Words.needing.contains(last) { return true }
        let isVerb =
            Words.verbs.contains(last) || Words.nounVerbs.contains(last)
            || (isPast(last) && lead.count > 1 && !Words.helpers.contains(lead[lead.count - 2]))
        return itemCount > 2 && !isVerb
    }

    private func opensItem(_ index: Int) -> Bool {
        let word = key(index)
        return ["a", "an", "some"].contains(word) || asksForSomething(at: index, after: .cardinal)
            || showsStatement(index, in: index..<index + 2)
            || (!Words.joins.contains(word) && !Words.portions.contains(word)
                && Words.acting.contains(key(index + 1)) && words[index].mark == nil)
    }

    private func isIntroduced(_ index: Int) -> Bool {
        announces(sentence(before: index)) || asksForList(before: index)
    }

    private func sectionStart(before index: Int) -> Int {
        guard index > 0, opensClause(index) else { return 0 }
        var start = index - 1
        while !(opensSentence(index) ? opensSentence(start) : opensClause(start)) { start -= 1 }
        return start
    }

    // ADR 0008 D149
    private func numberedMarkers(anywhere: Bool = false) -> [Marker] {
        var markers: [Marker] = []
        var index = 0
        while index < words.count {
            guard let marker = numberMarker(at: index, after: markers, anywhere: anywhere) else {
                index += 1
                continue
            }
            if let first = markers.first {
                if marker.kind == first.kind {
                    guard marker.value == markers.count + 1 else { return [] }
                    markers.append(marker)
                }
            } else if marker.value == 1 {
                markers.append(marker)
            }
            index = marker.content
        }
        guard markers.count > 1, !goesOn(after: markers), !describes(markers) else { return [] }
        markers = ended(markers)
        let isUnread = words.indices.dropFirst(markers[0].start).contains { index in
            words[index].key == "next" && words[index].pauses && opensSentence(index)
                && !markers.contains { ($0.start..<$0.content).contains(index) }
        }
        return !isUnread && isTold(markers) ? markers : []
    }

    private func sequencedMarkers() -> [Marker] {
        let opening = words.indices.first { index in
            words[index].key == "first" && words[index].isHeard && words[index].pauses
                && opensClause(openerStart(before: index))
        }
        guard let opening else { return [] }
        func marker(_ value: Int, at index: Int) -> Marker {
            Marker(
                kind: .ordinal, value: value, index: index, start: openerStart(before: index),
                content: index + 1, trust: .sure)
        }
        let first = marker(1, at: opening)
        let lead = sentence(before: first.start)
        guard
            lead.first == "to" || lead.starts(with: ["how", "to"])
                || asksForList(before: first.start)
        else { return [] }
        var markers = [first]
        for index in words.indices.dropFirst(opening + 1).dropLast() {
            if number(at: index)?.kind == .ordinal { return [] }
            let word = words[index]
            let isLast = Words.closers.contains(word.key)
            guard isLast || Words.sequence.contains(word.key), word.isHeard, word.pauses,
                opensSentence(openerStart(before: index)),
                !Words.closers.contains(key(index + 1)) || !words[index + 1].pauses
            else { continue }
            markers.append(marker(markers.count + 1, at: index))
            if isLast { break }
        }
        return markers.count > 2 && markers.allSatisfy { ordersSomething($0.content) }
            ? settled(markers) : []
    }

    private func ordersSomething(_ index: Int) -> Bool {
        guard index < words.count else { return false }
        let word = key(index)
        let next = key(index + 1)
        return asksForSomething(at: index, after: .cardinal)
            || (word == "let" && next != "me" && next != "us")
            || (!Words.neverRequests.contains(word) && Words.requested.contains(next))
    }

    private func isTold(_ markers: [Marker]) -> Bool {
        guard let first = markers.first, Set(markers.map(\.entry)).count == 1,
            markers.count > 2 || !markers.contains(where: \.needsThree)
        else { return false }
        if first.saysNumber { return true }
        let lead = sentence(before: first.start)
        let isTitled = announces(lead) || isTitle(lead)
        let stops = markers.dropFirst().map(\.start) + [words.count]
        let isWritten = key(first.content - 1).allSatisfy(Self.digits.contains)
        let isAsked = asksForList(before: first.start, isPair: markers.count == 2 && !isWritten)
        if markers.contains(where: { $0.trust == .weak }) {
            guard markers.count > 2, isAsked || isTitled else { return false }
        }
        let opens =
            opensSentence(first.start) || words[first.start - 1].mark == ":" || greets(lead)
        let standAlone = opens && markers.dropFirst().allSatisfy { opensSentence($0.start) }
        let statements = zip(markers, stops).filter { isStatement($0.content..<$1) }.count
        if statements > 0 {
            guard (isAsked && standAlone) || !markers.contains(where: { givesReason($0.content) })
            else { return false }
            return isAsked || (standAlone && first.noun == "step")
                || (markers.count > 2 && standAlone && isTitle(lead)
                    && statements * 2 < markers.count && ordersSomething(first.content))
        }
        if standAlone { return true }
        guard !markers.contains(where: { Words.asides.contains(words[$0.content].key) }),
            !zip(markers, stops).contains(where: { isSubject($0.content..<$1) })
        else { return false }
        return opens || isTitled || announces(lead, itemCount: markers.count)
            || lead.starts(with: ["to", "do"]) || markers.count > 2
    }

    private func isSubject(_ item: Range<Int>) -> Bool {
        let end = sentenceEnd(from: item.lowerBound, to: item.upperBound)
        return (item.lowerBound..<end).dropFirst().contains {
            words[$0 - 1].mark != nil && Words.acting.contains(words[$0].key)
        }
    }

    private func asksForList(before index: Int, isPair: Bool = false) -> Bool {
        guard index > 0 else { return false }
        let start = sentenceStart(of: index - 1)
        let clause = (start + 1..<max(index, start + 1)).last { words[$0 - 1].mark != nil }
        let isQuestion = words[index - 1].mark == "?"
        return [start, clause ?? start].contains {
            asksForList(keys($0..<index), asQuestion: isQuestion, isPair: isPair)
        }
    }

    private func asksForList(_ said: [String], asQuestion: Bool, isPair: Bool) -> Bool {
        var keys = Array(said.drop(while: Words.openers.contains))
        if keys.suffix(4).contains(where: ["following", "follows"].contains)
            || keys.starts(with: ["to", "do"])
            || zip(keys, zip(keys.dropFirst(), keys.dropFirst(2))).contains(where: {
                Words.making.contains($0) && $1.0 == "a" && $1.1 == "list"
            })
        {
            return true
        }
        guard let first = keys.first, let last = keys.last else { return false }
        if !asQuestion, Words.askers.contains(first) {
            return keys.count > 1 && !Words.helpers.contains(keys[1])
                && !keys.contains(where: ["is", "are", "was", "were"].contains)
                && keys.dropFirst().contains {
                    Words.people.contains($0) || $0 == "to" || isPast($0)
                }
        }
        let isShown = Words.here.contains(first) || last == "is" || last == "are"
        if Words.here.contains(first) {
            keys.removeFirst()
            if keys.first == "is" || keys.first == "are" { keys.removeFirst() }
        }
        var isPlain = true
        for (index, word) in keys.enumerated() {
            if isPlain, !asQuestion, isShown {
                if Words.askedFor.contains(word) || Words.listNames.contains(word) { return true }
            } else if isPlain, !asQuestion {
                if let answer = titlesList(index, in: keys, isPair: isPair) { return answer }
            } else if !isPlain, Words.askedFor.contains(word), isCounted(index, in: keys) {
                return true
            }
            if Words.endsPlainWords.contains(word) || isPast(word) { isPlain = false }
        }
        return false
    }

    private func titlesList(_ index: Int, in keys: [String], isPair: Bool) -> Bool? {
        let noun = keys[index]
        guard Words.things.contains(noun) || Words.listNames.contains(noun) else { return nil }
        let rest = keys.dropFirst(index + 1)
        guard let next = rest.first else {
            guard index > 0 else { return true }
            return !(isPair && Words.vague.contains(noun) && isCounted(index, in: keys))
                && !Words.judgements.contains(keys[index - 1])
                && (noun.hasSuffix("s") || Words.determiners.contains(keys[index - 1]))
        }
        if Words.subjects.contains(next) || Words.people.contains(next)
            || ["this", "that", "these", "those"].contains(next)
        {
            return true
        }
        guard Words.titleLinks.contains(next) else { return nil }
        return !rest.contains { Words.helpers.contains($0) || isPast($0) }
    }

    private func isCounted(_ index: Int, in keys: [String]) -> Bool {
        keys[max(0, index - 4)..<index].contains {
            Words.quantities.contains($0) || Words.cardinals[$0] != nil
                || $0.allSatisfy(Self.digits.contains)
        }
    }

    private func isStatement(_ item: Range<Int>) -> Bool {
        let start = item.lowerBound + (key(item.lowerBound) == "please" ? 1 : 0)
        let first = key(start)
        let next = key(start + 1)
        if Words.spoken.contains(first) { return true }
        let last = (start..<item.upperBound).first {
            words[$0].mark != nil || ($0 + 1 < words.count && words[$0 + 1].hasBreakBefore)
        }
        var end = last.map { $0 + 1 } ?? item.upperBound
        if Words.verbs.contains(first) || Words.nounVerbs.contains(first),
            first != "do" || !Words.people.contains(next)
        {
            if Words.verbs.contains(first) || Words.objects.contains(next) { return false }
            end = (start + 1..<max(end, start + 1)).first { Words.links.contains(key($0)) } ?? end
        } else if start + 1 < end, !Words.neverRequests.contains(first),
            Words.requested.contains(next)
        {
            return false
        }
        return (start..<max(end, start)).contains { showsStatement($0, in: start..<end) }
    }

    private func showsStatement(_ index: Int, in clause: Range<Int>) -> Bool {
        let word = key(index)
        let last = index > clause.lowerBound ? key(index - 1) : ""
        let next = index + 1 < clause.upperBound ? key(index + 1) : ""
        if let subject = words[index].contraction, Words.contracting.contains(subject) {
            return true
        }
        if Words.speakers.contains(word) { return true }
        if Words.people.contains(word), !next.isEmpty,
            !Words.beforeThings.contains(last) || Words.links.contains(last)
        {
            return true
        }
        if index == clause.lowerBound {
            return givesReason(index)
                || (Words.acting.contains(word) && Words.determiners.contains(next)
                    && !Words.imperativeHelpers.contains(word))
        }
        if word == "who" { return true }
        let followsNoun = !Words.nounFollows.contains(last)
        if Words.acting.contains(word) {
            return followsNoun
                && (!Words.helpers.contains(word) || (!next.isEmpty && next != "of"))
        }
        if isPast(word) { return followsNoun && !isAmount(last) }
        guard !Words.beforeThings.contains(last) else { return false }
        if Words.object.contains(word), index > clause.lowerBound + 1 {
            return !isAmount(last) && !Words.measures.contains(last)
        }
        return last.hasSuffix("s") && !last.hasSuffix("ss") && Words.verbs.contains(word)
    }

    private func givesReason(_ index: Int) -> Bool {
        let next = key(index + 1)
        return key(index) == "because"
            || (key(index) == "that"
                && (Words.people.contains(next) || Words.determiners.contains(next)))
    }

    private func isAmount(_ word: String) -> Bool {
        SpokenCleanup.spelledNumbers.contains(word)
            || (!word.isEmpty && word.allSatisfy(Self.digits.contains))
    }

    private func isPast(_ word: String) -> Bool {
        Words.past.contains(word)
            || (word.hasSuffix("ed") && !word.hasSuffix("eed") && !Words.notPast.contains(word))
    }

    private func openerStart(before index: Int) -> Int {
        var start = index
        while start > 0, Words.openers.contains(words[start - 1].key), words[start - 1].isHeard,
            words[start - 1].mark == nil || words[start - 1].mark == ",",
            !words[start].hasBreakBefore
        {
            start -= 1
        }
        return start
    }

    private func countsOn(to index: Int) -> Bool {
        var index = index
        while isNumber(index) {
            if opensClause(index) { return true }
            index -= 1
        }
        return false
    }

    private func isPartOfSentence(_ start: Int, isPaused: Bool) -> Bool {
        let last = key(start - 1)
        return Words.determiners.contains(last)
            || (Words.countedAfter.contains(last)
                && !(isPaused ? Words.leadingIn.contains(last) : last == "to"))
    }

    private func numberMarker(at index: Int, after markers: [Marker], anywhere: Bool) -> Marker? {
        guard let spoken = number(at: index) else { return nil }
        let last = words[spoken.last]
        let content = spoken.last + 1
        guard content < words.count, !(spoken.last > index && last.hasBreakBefore) else {
            return nil
        }
        let start = openerStart(before: index)
        let isJoined = start < index
        let before = start > 0 ? words[start - 1] : nil
        let isClause = opensClause(start)
        let noun = spoken.last > index ? words[index].key : nil
        if noun != "number", isClause, !opensSentence(start), countsOn(to: start - 1) { return nil }
        let next = words[content].key
        let mayBe =
            Words.unsure.contains(next) && opensSentence(start) && last.pauses
            && !isNumber(content + 1)
        guard !next.isEmpty, mayBe || !Words.doubts.contains(next) else { return nil }
        var needsThree = false
        if isNumber(content) {
            needsThree = !opensSentence(start) && noun == nil
            guard last.pauses, countsSomething(content), anywhere || !needsThree else { return nil }
        }
        func marker(_ trust: Trust, needsThree: Bool = false) -> Marker {
            Marker(
                kind: spoken.kind, value: spoken.value, index: index, start: start,
                content: content, trust: trust, noun: noun, needsThree: needsThree)
        }
        let isFirst =
            anywhere && spoken.value == 1 && !isClause && noun != "number"
            && !isPartOfSentence(start, isPaused: last.pauses)
        if last.pauses {
            let isDigits = last.key.contains(where: Self.digits.contains)
            if before?.mark == ",", last.mark == "." || last.mark == ";", !isDigits { return nil }
            let isWritten = isDigits && last.mark == "."
            let continues =
                isJoined && markers.allSatisfy(\.isSure)
                && (markers.count > 1
                    || (isWritten && markers.contains { isAnnounced($0.start) }))
            if isClause || continues || (spoken.value == 1 && isAnnounced(index)) {
                return marker(.sure, needsThree: needsThree)
            }
            let isLater =
                anywhere && spoken.value > 1 && isWritten && !isNumber(content)
                && !words[content].isCapitalized
            return isFirst || isLater ? marker(.sure, needsThree: true) : nil
        }
        guard last.mark == nil else { return nil }
        let isNextVerb =
            spoken.kind == .cardinal && markers.count > 1 && spoken.value == markers.count + 1
            && Words.nounVerbs.contains(next)
        if isNextVerb || asksForSomething(at: content, after: spoken.kind)
            || Words.ordinalAdverbs[last.key] != nil
        {
            if !isClause, !isJoined, noun != "number" {
                if spoken.value == 1 {
                    guard isAnnounced(index) else {
                        return isFirst ? marker(.fair, needsThree: true) : nil
                    }
                } else {
                    let counted =
                        spoken.kind == .cardinal ? Words.countedAfter : Words.determiners
                    guard !counted.contains(words[index - 1].key) else { return nil }
                }
            }
            return marker(.fair)
        }
        if spoken.kind == .ordinal, opensSentence(start), Words.subjects.contains(next) {
            return marker(.fair)
        }
        return opensSentence(start) && Words.naming.contains(next) ? marker(.weak) : nil
    }

    private func countsSomething(_ index: Int) -> Bool {
        let thing = (index..<words.count).first { !isNumber($0) || words[$0].mark != nil }
        return thing.map { !isNumber($0) && !Words.doubts.contains(key($0)) } ?? false
    }

    private func number(at index: Int) -> (kind: Kind, value: Int, last: Int)? {
        var last = index
        if words[index].mark == nil, words[index].isHeard, index + 1 < words.count,
            Words.prefixes.contains(words[index].key) || isEntry(index)
        {
            last = index + 1
        }
        let word = words[last]
        guard word.isHeard, word.isPlain else { return nil }
        if let value = Words.cardinals[word.key] { return (.cardinal, value, last) }
        if word.key.count < 3, word.key.allSatisfy(Self.digits.contains), word.key.first != "0",
            let value = Int(word.key)
        {
            return (.cardinal, value, last)
        }
        guard last == index,
            let value = Words.ordinals[word.key] ?? Words.ordinalAdverbs[word.key]
        else { return nil }
        return (.ordinal, value, last)
    }

    private func isEntry(_ index: Int) -> Bool {
        Words.entries.contains(words[index].key) && words[index + 1].pauses
            && opensSentence(openerStart(before: index))
    }

    private func asksForSomething(at index: Int, after kind: Kind) -> Bool {
        var index = index
        if key(index) == "please", words[index].mark == nil { index += 1 }
        let verb = key(index)
        if Words.verbs.contains(verb) { return true }
        guard Words.nounVerbs.contains(verb), words[index].mark == nil else { return false }
        let object = key(index + 1)
        if kind == .cardinal, !words[index].isCapitalized, isName(index + 1) { return true }
        return (kind == .cardinal ? Words.objects : Words.ordinalObjects).contains(object)
            || (object == "to" && Words.towardVerbs.contains(verb))
    }

    private func isName(_ index: Int) -> Bool {
        words.indices.contains(index) && words[index].isCapitalized
            && !Words.subjects.contains(words[index].key)
    }

    private func goesOn(after markers: [Marker]) -> Bool {
        guard let last = markers.last else { return false }
        let isSure = markers.allSatisfy(\.isSure)
        return (last.content..<words.count).contains { index in
            guard let next = number(at: index), next.kind == last.kind,
                next.value == last.value + 1
            else { return false }
            return !isSure || words[next.last].pauses
                || (index > last.content && opensClause(index))
        }
    }

    private func describes(_ markers: [Marker]) -> Bool {
        guard markers.first?.kind == .ordinal, !markers.allSatisfy(\.isSure) else { return false }
        let stops = markers.dropFirst().map(\.start) + [words.count]
        return zip(markers, stops).contains { marker, stop in
            Words.nounVerbs.contains(words[marker.content].key)
                && words[marker.content..<stop].contains { Words.tensed.contains($0.key) }
        }
    }

    // ADR 0008 D151
    private func bulletMarkers() -> [Marker] {
        let places = words.indices.filter { index in
            words[index].key == "bullet" && words[index].isHeard
                && !(words[index].mark == nil && Words.notBullets.contains(key(index + 1)))
        }
        guard let opening = places.first else { return [] }
        let isRunning =
            places.count > 1 && words[opening...].dropLast().allSatisfy { $0.mark == nil }
        let isCounted = places.enumerated().allSatisfy { place, index in
            let count = isPoint(index) ? number(after: index + 1) : nil
            return count?.kind == .cardinal && count?.value == place + 1
        }
        var markers: [Marker] = []
        for place in places {
            let marker = bulletMarker(
                at: place, after: markers.count, of: places.count, isRunning: isRunning,
                isCounted: isCounted)
            if let marker {
                markers.append(marker)
            } else if !isPoint(place) || !isMentioned(place, after: markers.count) {
                return []
            }
        }
        let saysPoints = isPoint(opening)
        guard let first = markers.first, markers.count > 1 || first.isSure,
            !readsAsSentence(markers, saysPoints: saysPoints, isRunning: isRunning)
        else { return [] }
        markers = settled(markers)
        for next in markers.indices.dropFirst() {
            let end = markers[next].start
            let start = sentenceStart(of: end - 1)
            guard start > markers[next - 1].content else { continue }
            if isHeading(start..<end, after: sentence(before: first.start)) {
                markers[next].heading = start
            } else if !saysPoints, !opensSentence(end) || isTitle(keys(start..<end)) {
                return []
            }
        }
        return settled(markers + closingMarker(after: markers[markers.count - 1]))
    }

    private func readsAsSentence(_ markers: [Marker], saysPoints: Bool, isRunning: Bool) -> Bool {
        guard markers.allSatisfy({ $0.trust == .weak }) else { return false }
        let countsUp = markers.enumerated().allSatisfy {
            Words.cardinals[key($1.content)] == $0 + 1
        }
        guard !countsUp else { return true }
        let said = markers.map { (subject: key($0.content), verb: key($0.content + 1)) }
        guard saysPoints else {
            return !isRunning
                && said.contains {
                    Words.finite.contains($0.verb) && !Words.subjects.contains($0.subject)
                }
        }
        return !isIntroduced(markers[0].start) && !isTitle(sentence(before: markers[0].start))
            && said.allSatisfy {
                Words.finite.contains($0.verb) && !Words.people.contains($0.subject)
                    && !Words.subjects.contains($0.subject)
            }
    }

    private func closingMarker(after last: Marker) -> [Marker] {
        let start = sentenceEnd(from: last.content, to: words.count)
        let closer = words.indices.dropFirst(start).dropLast().prefix(2).first {
            Words.closers.contains(words[$0].key)
        }
        guard let closer, openerStart(before: closer) == start, words[closer].isHeard,
            words[closer].pauses
        else { return [] }
        return [
            Marker(
                kind: .bullet, value: 0, index: closer, start: start, content: closer + 1,
                trust: .fair)
        ]
    }

    private func isPoint(_ index: Int) -> Bool {
        matches(["bullet", "point"], at: index)
    }

    private func number(after index: Int) -> (kind: Kind, value: Int, last: Int)? {
        index + 1 < words.count ? number(at: index + 1) : nil
    }

    private func isMentioned(_ bullet: Int, after count: Int) -> Bool {
        let isPlaced = isNumber(bullet - 1) || Words.bulletOrder.contains(key(bullet - 1))
        if Words.determiners.contains(key(bullet - (isPlaced ? 2 : 1))) { return true }
        guard let found = number(after: bullet + 1) else { return false }
        return found.value != count + 1 && !countsSomething(bullet + 2)
    }

    // ADR 0008 D151
    private func isHeading(_ heading: Range<Int>, after lead: [String]) -> Bool {
        let lead = withoutDeterminer(lead)
        let said = withoutDeterminer(keys(heading))
        guard let first = said.first, let last = said.last, let opening = lead.first else {
            return false
        }
        if first == opening, isTitle(said) || said.dropFirst().first == "that" { return true }
        return said.count < 4 && isTitle(said)
            && (Words.listWords.contains(last) || Words.listNames.contains(last))
    }

    private func withoutDeterminer(_ keys: [String]) -> [String] {
        let said = Array(keys.drop(while: Words.openers.contains))
        return said.first.map(Words.determiners.contains) ?? false ? Array(said.dropFirst()) : said
    }

    private func bulletMarker(
        at bullet: Int, after count: Int, of total: Int, isRunning: Bool, isCounted: Bool
    ) -> Marker? {
        let saysPoint = isPoint(bullet)
        let isPlaced =
            bullet > 0 && Words.bulletOrder.contains(words[bullet - 1].key)
            && words[bullet - 1].mark == nil && words[bullet - 1].isHeard
            && !words[bullet].hasBreakBefore
        let index = isPlaced ? bullet - 1 : bullet
        var start = openerStart(before: index)
        if saysPoint, count > 0 { start = joined(at: index, after: 0) }
        let isClause = opensClause(start)
        var last = saysPoint ? bullet + 1 : bullet
        if words[last].mark == nil, let found = number(after: last) {
            if saysPoint, found.value != count + 1, !isClause, !countsSomething(last + 1) {
                return nil
            }
            if found.kind == .cardinal, isCounted || words[found.last].pauses {
                last = found.last
            }
        }
        let content = last + 1
        let isPaused = words[last].pauses
        guard content < words.count, words[last].mark == nil || isPaused else { return nil }
        func marker(_ trust: Trust) -> Marker {
            Marker(
                kind: .bullet, value: 0, index: index, start: start, content: content, trust: trust)
        }
        let prior = key(start - 1)
        if isPlaced, ["new", "next"].contains(words[index].key) {
            guard isClause || !Words.determiners.contains(prior) else { return nil }
            return marker(opensSentence(start) && isPaused ? .sure : .fair)
        }
        if isClause, isPaused { return marker(.fair) }
        let isShown = saysPoint && (prior == "is" || prior == "are")
        let next = words[content].key
        if !isClause {
            guard !["and", "or", "but"].contains(next) else { return nil }
            if saysPoint, count > 0 {
                guard !Words.articles.contains(prior) else { return nil }
            } else {
                let leadsIn =
                    isShown
                    || (saysPoint && (isPaused || total > 2) && Words.leadingIn.contains(prior))
                guard !isNumber(start - 1), !Words.determiners.contains(prior),
                    leadsIn || !Words.joins.contains(prior)
                else { return nil }
            }
        }
        if saysPoint, isPaused, !isPlaced { return marker(.fair) }
        guard !isPaused, saysPoint || !isPlaced else { return nil }
        let isCut =
            isClause || (isRunning && count > 0) || isShown || announces(sentence(before: bullet))
            || (saysPoint && opensPoint(content, from: start, after: count, of: total))
        guard isCut else { return nil }
        if Words.acting.contains(next) {
            let after = key(content + 1)
            return saysPoint && (Words.people.contains(after) || Words.subjects.contains(after))
                ? marker(.weak) : nil
        }
        if saysPoint {
            let isWhole = start == 0 && Words.joins.contains(next)
            return isWhole || Words.goingAfter.contains(next) ? nil : marker(.weak)
        }
        return Words.joins.contains(next) || isPast(next) ? nil : marker(.weak)
    }

    private func opensPoint(
        _ content: Int, from start: Int, after count: Int, of total: Int
    ) -> Bool {
        let lead = sentence(before: start)
        let prior = key(start - 1)
        return count > 0 || isIntroduced(start) || (isTitle(lead) && max(lead.count, total) > 2)
            || Words.determiners.contains(key(content)) || opensItem(content)
            || (total > 2 && (Words.needing.contains(prior) || Words.leadingIn.contains(prior)))
    }

    private func trigger() -> (
        start: Int, content: Int, opensSentence: Bool, isBulleted: Bool
    )? {
        for start in words.indices {
            var phrase = start
            if ["in", "as"].contains(words[start].key), words[start].mark == nil {
                phrase += 1
                if key(phrase) == "a", words[phrase].mark == nil { phrase += 1 }
            }
            let phrases =
                Words.bulletPhrases + [Words.numberPhrase] + (phrase > start ? [["bullets"]] : [])
            guard let said = phrases.first(where: { matches($0, at: phrase) }) else { continue }
            let content = phrase + said.count
            guard content < words.count, words[start..<content].allSatisfy(\.isHeard),
                let mark = words[content - 1].mark, [".", ",", ":"].contains(mark)
            else { continue }
            let isBulleted = said != Words.numberPhrase
            if opensSentence(start) { return (start, content, true, isBulleted) }
            let before = keys(sentenceStart(of: start)..<start)
            if (mark == ":" && words[start - 1].mark == "," && isTitle(before))
                || (phrase > start && isOwnPlan(before))
            {
                return (start, content, false, isBulleted)
            }
        }
        return nil
    }

    private func pointedList() -> SpokenList? {
        guard let asked = trigger() else { return nil }
        let isPaused = words[asked.content - 1].mark == ","
        let end = closing(from: asked.content, to: words.count)
        let first = sentenceEnd(from: asked.content, to: end)
        let items = series(asked.content..<first, afterPause: isPaused)
        if items.count > 2 || (items.count == 2 && first == end && !isPaused) {
            return SpokenList(
                isBulleted: asked.isBulleted, items: items, lead: asked.start, end: first)
        }
        guard !isPaused else { return nil }
        var sentences: [Range<Int>] = []
        var start = asked.content
        while start < end {
            let stop = sentenceEnd(from: start, to: end)
            sentences.append(start..<stop)
            start = stop
        }
        guard sentences.count > 1, sentences.allSatisfy(saysSomething),
            asked.opensSentence || sentences.allSatisfy({ startsWithVerb($0.lowerBound) })
        else { return nil }
        return SpokenList(
            isBulleted: asked.isBulleted, items: sentences, lead: asked.start, end: end)
    }

    private func series(_ range: Range<Int>, afterPause: Bool) -> [Range<Int>] {
        var items: [Range<Int>] = []
        var start = range.lowerBound
        var endsInAnd = false
        for index in range
        where index == range.upperBound - 1 || words[index].mark == "," || words[index].mark == ";"
        {
            endsInAnd = !items.isEmpty && words[start].key == "and"
            if endsInAnd { start += 1 }
            guard start <= index else { return [] }
            items.append(start..<(index + 1))
            start = index + 1
        }
        guard let last = items.last else { return [] }
        let ands = items.map { item in
            item.dropFirst().dropLast().filter { words[$0].key == "and" }
        }
        if !endsInAnd, ands.dropLast().allSatisfy(\.isEmpty), let and = ands.last?.first,
            ands.last?.count == 1, and - last.lowerBound <= 4, last.upperBound - and <= 5,
            startsWithVerb(last.lowerBound) == startsWithVerb(and + 1)
        {
            items.removeLast()
            items += [last.lowerBound..<and, (and + 1)..<last.upperBound]
        }
        let verbs = items.map { startsWithVerb($0.lowerBound) }
        guard verbs.first == false || !verbs.contains(false) else { return [] }
        let readsAsSeries = zip(items, verbs).allSatisfy { item, isVerb in
            let said = keys(item)
            guard let first = said.first, !Words.asides.contains(first) else { return false }
            guard afterPause, !isVerb else { return true }
            return item.count <= 3 && Words.finite.isDisjoint(with: said)
        }
        return readsAsSeries ? items : []
    }

    // ADR 0008 D152
    func takesColon(before mark: Int, itemCount: Int) -> Bool {
        let start = sentenceStart(of: mark - 1)
        var said = keys(start..<mark)
        if let first = said.first, Words.greetings.contains(first) {
            let comma = (start..<mark).first { words[$0].mark == "," } ?? mark - 1
            said = keys(comma + 1..<mark)
        }
        return switch words[mark - 1].mark {
        case nil: true
        case ".": introduces(said, itemCount: itemCount)
        case ",", ";": !Words.bare.isSuperset(of: said)
        default: false
        }
    }

    private func introduces(_ keys: [String], itemCount: Int) -> Bool {
        guard let first = keys.first, first != "thanks", first != "thank" else { return false }
        return Words.here.contains(first) || keys.last == "these"
            || Words.pointingAhead.contains(Array(keys.suffix(2)))
            || !Words.listWords.isDisjoint(with: keys)
            || countsThings(keys, orExactly: itemCount) || isTitle(keys)
            || (isHalfSaid(keys) && !hasClause(Array(keys.dropFirst(2))))
    }

    private func isHalfSaid(_ keys: [String]) -> Bool {
        guard keys.count > 1 else { return false }
        return (keys[0] == "to" && keys[1] == "do")
            || (Words.links.contains(keys[0]) && Words.subjects.contains(keys[1]))
    }

    private func announces(_ keys: [String], itemCount: Int = 0) -> Bool {
        guard let last = keys.last else { return false }
        let isOpen = last == "is" || last == "are"
        if isOpen, keys.first(where: { !Words.openers.contains($0) }) == "what" { return true }
        return Words.headings.contains(last) || countsThings(keys, orExactly: itemCount)
            || (!Words.listWords.isDisjoint(with: keys) && (isOpen || isTitle(keys)))
    }

    private func isAnnounced(_ index: Int) -> Bool {
        guard index > 0 else { return false }
        return announces(keys(max(sentenceStart(of: index - 1), index - 8)..<index))
    }

    private func greets(_ keys: [String]) -> Bool {
        keys.count < 5 && keys.first.map(Words.greetings.contains) ?? false
    }

    private func isTitle(_ keys: [String]) -> Bool {
        guard let first = keys.first, !Words.bare.contains(first), !Words.verbs.contains(first),
            !Words.greetings.contains(first)
        else { return false }
        if keys.count > 1 {
            let next = keys[1]
            if Words.nounVerbs.contains(first), Words.objects.contains(next) { return false }
            if Words.askers.contains(first), next != "a", next != "an" { return true }
            if Words.subjects.contains(next), first == "people" || first.hasSuffix("s"),
                !Words.notPlurals.contains(first)
            {
                return true
            }
            if !Words.beforeThings.contains(first), !Words.portions.contains(first),
                Words.ordinalObjects.contains(next)
            {
                return false
            }
        }
        return !hasClause(keys)
    }

    private func hasClause(_ keys: [String]) -> Bool {
        zip([""] + keys, keys).contains { last, word in
            Words.clauseWords.contains(word)
                || (isPast(word) && !Words.determiners.contains(last))
        }
    }

    private func countsThings(_ keys: [String], orExactly count: Int = 0) -> Bool {
        keys.indices.contains { index in
            if Words.things.contains(keys[index]), isCounted(index, in: keys) { return true }
            return count > 1 && keys[index].hasSuffix("s")
                && !Words.notCounted.contains(keys[index])
                && keys[max(0, index - 2)..<index].contains {
                    (Words.cardinals[$0] ?? Int($0)) == count
                }
        }
    }

    private func isOwnPlan(_ keys: [String]) -> Bool {
        guard let first = keys.first, Words.planners.contains(first), countsThings(keys),
            Words.others.isDisjoint(with: keys)
        else { return false }
        return !Words.having.isDisjoint(with: keys)
            || zip(keys, keys.dropFirst()).contains { $0 == "to" && Words.planned.contains($1) }
    }

    // ADR 0008 D153
    private func listEnd(from start: Int, after earlier: [Range<Int>]) -> Int {
        let end = closing(from: start, to: words.count)
        guard !earlier.contains(where: { $0.dropLast().contains(where: isDone) }) else {
            return end
        }
        return (start..<end).first(where: isDone).map { $0 + 1 } ?? end
    }

    private func isDone(_ index: Int) -> Bool {
        let word = words[index]
        guard word.endsSentence, !word.isShortened, index + 1 < words.count else { return false }
        return word.mark != "." || words[index + 1].isCapitalized
    }

    private func closing(from start: Int, to end: Int) -> Int {
        for index in (start..<end).dropFirst() {
            if words[index].hasBreakBefore { return index }
            let opener = openerStart(before: index)
            let isClosing = Words.closingsAnywhere.contains { matches($0, at: index) }
            if opener > start, opensSentence(opener),
                isClosing || Words.closings.contains(where: { matches($0, at: index) })
            {
                return opener
            }
            if isClosing, opensClause(index) { return index }
        }
        return end
    }

    private func saysSomething(_ item: Range<Int>) -> Bool {
        let said = item.filter { !words[$0].key.isEmpty }
        guard let first = said.first, !said.allSatisfy(isNumber) else { return false }
        return said.count > 1 || !Words.bare.contains(words[first].key)
    }

    private func startsWithVerb(_ index: Int) -> Bool {
        let word = key(index)
        return Words.verbs.contains(word) || Words.nounVerbs.contains(word)
            || Words.requests.contains(word)
    }

    private func isNumber(_ index: Int) -> Bool {
        let word = key(index)
        return SpokenCleanup.spelledNumbers.contains(word) || Words.ordinals[word] != nil
            || Words.ordinalAdverbs[word] != nil || word.contains(where: Self.digits.contains)
    }

    private func key(_ index: Int) -> String {
        words.indices.contains(index) ? words[index].key : ""
    }

    private func keys(_ range: Range<Int>) -> [String] {
        words[range].map(\.key).filter { !$0.isEmpty }
    }

    private func sentence(before index: Int) -> [String] {
        index > 0 ? keys(sentenceStart(of: index - 1)..<index) : []
    }

    private func matches(_ phrase: [String], at index: Int) -> Bool {
        guard index + phrase.count <= words.count else { return false }
        return phrase.indices.allSatisfy { place in
            let word = words[index + place]
            return word.key == phrase[place]
                && (place == 0 || !word.hasBreakBefore)
                && (place == phrase.count - 1 || word.mark == nil)
        }
    }

    private func opensSentence(_ index: Int) -> Bool {
        index == 0 || words[index - 1].endsSentence || words[index].hasBreakBefore
    }

    private func opensClause(_ index: Int) -> Bool {
        opensSentence(index) || words[index - 1].mark != nil
    }

    private func sentenceStart(of index: Int) -> Int {
        var start = index
        while !opensSentence(start) { start -= 1 }
        return start
    }

    private func sentenceEnd(from start: Int, to end: Int) -> Int {
        let last = (start..<end).first { index in
            words[index].endsSentence || (index + 1 < end && words[index + 1].hasBreakBefore)
        }
        return last.map { $0 + 1 } ?? end
    }
}
