import AwaazCore

// ADR 0008 D148
struct SpokenList {
    let isBulleted: Bool
    let items: [Range<Int>]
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
        case newBullet
        case bulletPoint
    }

    private enum Trust {
        case sure
        case fair
        case weak
    }

    private struct Marker {
        let kind: Kind
        let value: Int
        let start: Int
        let content: Int
        let trust: Trust
        var noun: String?

        var isSure: Bool { trust == .sure }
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
                    start: start, end: end, key: atom.key, mark: mark, markStart: markStart,
                    markEnd: markEnd,
                    isPlain: said.lowercased() == atom.key,
                    isShortened: atom.key.count < 2 || said.contains(".")
                        || Words.titles.contains(atom.key),
                    isCapitalized: atom.isCapitalized,
                    isHeard: !written.contains { $0.overlaps(atom.range) }, hasBreakBefore: hasBreak
                ))
        }
        self.words = words
    }

    func list() -> SpokenList? {
        let numbered = numberedMarkers()
        let markers = numbered.isEmpty ? bulletMarkers() : numbered
        guard let first = markers.first, let last = markers.last else { return pointedList() }
        let earlier = zip(markers, markers.dropFirst()).map { $0.content..<$1.start }
        let end = listEnd(from: last.content, after: earlier)
        let items = earlier + [last.content..<end]
        guard items.allSatisfy(saysSomething) else { return nil }
        if !numbered.isEmpty, let asked = trigger(), asked.content == first.start {
            return SpokenList(
                isBulleted: asked.isBulleted, items: items, lead: asked.start, end: end)
        }
        return SpokenList(isBulleted: numbered.isEmpty, items: items, lead: first.start, end: end)
    }

    // ADR 0008 D149
    private func numberedMarkers() -> [Marker] {
        var markers: [Marker] = []
        var index = 0
        while index < words.count {
            guard let marker = numberMarker(at: index, after: markers) else {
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
        guard markers.count > 1, let first = markers.first, let last = markers.last else {
            return []
        }
        if markers.contains(where: { $0.trust == .weak }) {
            guard markers.count > 2, isAnnounced(first.start),
                markers.allSatisfy({ opensSentence($0.start) })
            else { return [] }
        }
        guard isTold(markers), !goesOn(after: markers), !describes(markers) else { return [] }
        let isRunning = !markers.dropFirst().allSatisfy { opensSentence($0.start) }
        for index in (last.content + 1..<words.count).dropLast()
        where Words.closers.contains(words[index].key) && words[index].isHeard
            && (words[index].mark == nil || words[index].mark == ",")
        {
            let start = openerStart(before: index)
            guard opensSentence(start) || (isRunning && opensClause(start)) else { continue }
            markers.append(
                Marker(
                    kind: last.kind, value: last.value + 1, start: start, content: index + 1,
                    trust: .sure))
            break
        }
        return markers
    }

    private func isTold(_ markers: [Marker]) -> Bool {
        guard let first = markers.first, markers.allSatisfy({ $0.noun == first.noun }) else {
            return false
        }
        let lead = sentence(before: first.start)
        if let noun = first.noun, !Words.entries.contains(noun),
            !countsThings(lead, orExactly: markers.count)
        {
            return false
        }
        if announces(lead, itemCount: markers.count) { return true }
        let opens =
            opensSentence(first.start) || words[first.start - 1].mark == ":" || greets(lead)
        if opens, markers.dropFirst().allSatisfy({ opensSentence($0.start) }) { return true }
        return (opens || lead.starts(with: ["to", "do"]))
            && markers.allSatisfy { asksForSomething(at: $0.content, after: $0.kind) }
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

    private func numberMarker(at index: Int, after markers: [Marker]) -> Marker? {
        guard let spoken = number(at: index) else { return nil }
        let last = words[spoken.last]
        let content = spoken.last + 1
        guard content < words.count, !(spoken.last > index && last.hasBreakBefore) else {
            return nil
        }
        let start = openerStart(before: index)
        let isJoined = start < index
        let before = start > 0 ? words[start - 1] : nil
        if before?.mark != nil, !opensSentence(start), isNumber(start - 1) { return nil }
        let next = words[content].key
        guard !next.isEmpty, !Words.doubts.contains(next) else { return nil }
        if isNumber(content) {
            guard last.pauses, opensSentence(start) || spoken.last > index, countsSomething(content)
            else { return nil }
        }
        let isClause = opensClause(start)
        let isNamed = spoken.last > index && !Words.prefixes.contains(words[index].key)
        func marker(_ trust: Trust) -> Marker {
            Marker(
                kind: spoken.kind, value: spoken.value, start: start, content: content,
                trust: trust, noun: isNamed ? words[index].key : nil)
        }
        if last.pauses {
            let isDigits = last.key.contains(where: Self.digits.contains)
            if before?.mark == ",", last.mark == "." || last.mark == ";", !isDigits { return nil }
            let isWritten = isDigits && last.mark == "."
            let continues =
                isJoined && markers.allSatisfy(\.isSure)
                && (markers.count > 1
                    || (isWritten && markers.contains { isAnnounced($0.start) }))
            let opens = isClause || continues || (spoken.value == 1 && isAnnounced(index))
            return opens ? marker(.sure) : nil
        }
        guard last.mark == nil else { return nil }
        if asksForSomething(at: content, after: spoken.kind)
            || Words.ordinalAdverbs[last.key] != nil
        {
            if !isClause, !isJoined {
                if spoken.value == 1 {
                    guard isAnnounced(index) else { return nil }
                } else {
                    let counted =
                        spoken.kind == .cardinal ? Words.countedAfter : Words.determiners
                    guard !counted.contains(words[index - 1].key) else { return nil }
                }
            }
            return marker(.fair)
        }
        guard opensSentence(start) else { return nil }
        if spoken.kind == .ordinal { return Words.subjects.contains(next) ? marker(.fair) : nil }
        return Words.naming.contains(next) ? marker(.weak) : nil
    }

    private func countsSomething(_ index: Int) -> Bool {
        words[index].mark == nil && index + 1 < words.count && !isNumber(index + 1)
            && !Words.doubts.contains(key(index + 1))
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
        let start = openerStart(before: index)
        guard opensSentence(start), words[index + 1].pauses else { return false }
        let noun = words[index].key
        return Words.entries.contains(noun) || keys(0..<start).contains(noun + "s")
    }

    private func asksForSomething(at index: Int, after kind: Kind) -> Bool {
        var index = index
        if words[index].key == "please", words[index].mark == nil { index += 1 }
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
        let unmarked = unmarkedBullets()
        guard unmarked.isEmpty else { return unmarked }
        var markers: [Marker] = []
        var index = 0
        while index < words.count {
            if let marker = bulletMarker(at: index, isFirst: markers.isEmpty) {
                markers.append(marker)
                index = marker.content
            } else {
                index += 1
            }
        }
        if markers.count > 1, markers[0].kind == .bulletPoint,
            markers.dropFirst().allSatisfy({ $0.kind == .newBullet })
        {
            return markers
        }
        markers.removeAll { $0.trust == .weak }
        guard let first = markers.first, markers.allSatisfy({ $0.kind == first.kind }),
            markers.count > 1 || first.isSure
        else { return [] }
        return markers
    }

    private func unmarkedBullets() -> [Marker] {
        let places = words.indices.dropLast(2).filter { matches(["bullet", "point"], at: $0) }
        guard let first = places.first, places.count > 1,
            words[first...].dropLast().allSatisfy({ $0.mark == nil }),
            opensClause(first) || announces(sentence(before: first)),
            places.allSatisfy(startsBullet)
        else { return [] }
        return places.map {
            Marker(kind: .bulletPoint, value: 0, start: $0, content: $0 + 2, trust: .fair)
        }
    }

    private func startsBullet(_ index: Int) -> Bool {
        let next = words[index + 2].key
        guard words[index].isHeard, words[index + 1].isHeard, !isNumber(index + 2),
            !Words.notBullets.contains(next), !Words.joins.contains(next)
        else { return false }
        guard !opensClause(index) else { return true }
        let before = words[index - 1].key
        return !isNumber(index - 1) && !Words.determiners.contains(before)
            && !Words.joins.contains(before)
    }

    private func bulletMarker(at index: Int, isFirst: Bool) -> Marker? {
        let isNew =
            matches(["new", "bullet"], at: index) || matches(["next", "bullet"], at: index)
        let bullet = isNew ? index + 1 : index
        guard key(bullet) == "bullet", words[index].isHeard, words[bullet].isHeard else {
            return nil
        }
        let last = matches(["bullet", "point"], at: bullet) ? bullet + 1 : bullet
        let content = last + 1
        guard content < words.count, !Words.notBullets.contains(words[content].key) else {
            return nil
        }
        let isClause = opensClause(index)
        if isNew {
            guard words[last].mark == nil || words[last].pauses,
                isClause || !Words.determiners.contains(key(index - 1))
            else { return nil }
            return Marker(
                kind: .newBullet, value: 0, start: index, content: content,
                trust: opensSentence(index) && words[last].pauses ? .sure : .fair)
        }
        let isPaused = isClause && words[last].pauses
        guard
            isPaused
                || (isFirst && last == bullet && opensSentence(index) && words[last].mark == nil)
        else { return nil }
        return Marker(
            kind: .bulletPoint, value: 0, start: index, content: content,
            trust: isPaused ? .fair : .weak)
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
    func takesColon(before list: SpokenList) -> Bool {
        let start = sentenceStart(of: list.lead - 1)
        var said = keys(start..<list.lead)
        if let first = said.first, Words.greetings.contains(first) {
            let comma = (start..<list.lead).first { words[$0].mark == "," } ?? list.lead - 1
            said = keys(comma + 1..<list.lead)
        }
        return switch words[list.lead - 1].mark {
        case nil: true
        case ".": introduces(said, itemCount: list.items.count)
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
    }

    private func announces(_ keys: [String], itemCount: Int = 0) -> Bool {
        guard let last = keys.last else { return false }
        return Words.headings.contains(last) || countsThings(keys, orExactly: itemCount)
            || (!Words.listWords.isDisjoint(with: keys)
                && (last == "is" || last == "are" || isTitle(keys)))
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
        }
        return !keys.contains { Words.clauseWords.contains($0) || $0.hasSuffix("ed") }
    }

    private func countsThings(_ keys: [String], orExactly count: Int = 0) -> Bool {
        keys.indices.contains { index in
            let near = keys[max(0, index - 4)..<index]
            if Words.things.contains(keys[index]),
                near.contains(where: {
                    Words.quantities.contains($0) || Words.cardinals[$0] != nil
                        || $0.allSatisfy(Self.digits.contains)
                })
            {
                return true
            }
            return count > 1 && keys[index].hasSuffix("s")
                && !Words.notCounted.contains(keys[index])
                && near.suffix(2).contains { (Words.cardinals[$0] ?? Int($0)) == count }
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
        guard !earlier.isEmpty, !earlier.contains(where: { $0.dropLast().contains(where: isDone) })
        else { return end }
        return (start..<end).first(where: isDone).map { $0 + 1 } ?? end
    }

    private func isDone(_ index: Int) -> Bool {
        let word = words[index]
        guard word.endsSentence, !word.isShortened, index + 1 < words.count else { return false }
        return word.mark != "." || words[index + 1].isCapitalized
    }

    private func closing(from start: Int, to end: Int) -> Int {
        (start..<end).dropFirst().first { index in
            words[index].hasBreakBefore
                || (opensClause(index)
                    && Words.closingsAnywhere.contains { matches($0, at: index) })
                || (opensSentence(index) && Words.closings.contains { matches($0, at: index) })
        } ?? end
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
