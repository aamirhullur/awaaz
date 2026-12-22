import Foundation

// ADR 0017 D58
struct TalkClues: Sendable {
    struct Point: Sendable {
        let names: Set<InvitedNames.Candidate>
        let voice: UUID
        let weight: Int
        let clue: NameClue
    }

    struct Denial: Hashable, Sendable {
        let voice: UUID
        let person: Int
    }

    enum Shape {
        case leading
        case trailing
        case inside
        case handed
    }

    private struct Place {
        let turn: Int
        let index: Int
        let said: TalkTurn.Said
        let speaker: MeetingTalk.Voice
    }

    static let opening = 12
    static let longestLead = 8
    static let longestPlace = 4
    static let longestRemark = 6
    static let questionTail = 8
    static let weak = 1
    static let clear = 2
    static let certain = 4

    let turns: [TalkTurn]
    let names: InvitedNames
    private(set) var points: [Point] = []
    private(set) var denials: [Denial: Int] = [:]
    private(set) var away: Set<Int> = []
    private(set) var words: [UUID: Int] = [:]

    init(_ turns: [TalkTurn], names: InvitedNames) {
        self.turns = turns
        self.names = names
        for (number, turn) in turns.enumerated() {
            guard let voice = turn.voice else { continue }
            if case .speaker(let id) = voice { words[id, default: 0] += turn.words }
            for (index, said) in turn.said.enumerated() {
                let place = Place(turn: number, index: index, said: said, speaker: voice)
                let own = introduce(place)
                address(place, besides: own)
            }
        }
    }

    // ADR 0017 D70
    private mutating func introduce(_ place: Place) -> Int? {
        let sentence = place.said.sentence
        let keys = sentence.keys
        let found = names.found(in: sentence)
        let said = turns[place.turn].said
        var first = TalkWords.opening(keys, from: 0)
        var isGreeted = Self.greets(keys.prefix(first))
        if isGreeted,
            let hailed = found.first(where: { $0.start == first && sentence.ends(at: $0.stop - 1) })
        {
            first = TalkWords.opening(keys, from: hailed.stop)
        } else if !isGreeted, place.index > 0 {
            let last = said[place.index - 1].sentence.keys
            isGreeted = Self.greets(last) && TalkWords.opening(last, from: 0) == last.count
        }
        let rest = keys.dropFirst(first)
        let own = TalkWords.ownName.first { rest.starts(with: $0) }
        let shown = TalkWords.shownName.first { rest.starts(with: $0) }
        let start = first + (own ?? shown ?? []).count
        guard start < keys.count else { return nil }
        let name = found.first { $0.start == start }
        var stop = name?.stop ?? start + 1
        if name == nil {
            while stop < keys.count, sentence.words[stop].isCapital, !sentence.ends(at: stop - 1) {
                stop += 1
            }
        }
        let isClosed = sentence.ends(at: stop - 1)
        let after = isClosed ? nil : sentence.key(at: stop)
        let speaks = Self.speaks(at: stop, in: sentence)
        let goesOn =
            after.map { TalkWords.afterOwnName.contains($0) } == true
            && !(after == "and" && Self.isSomeone(at: stop + 1, among: found, in: sentence))
        let end = speaks ? stop + 1 : stop
        let isAsked =
            sentence.isQuestion && (end == keys.count || sentence.isTagged(after: stop - 1))
        guard speaks || ((own ?? shown) != nil && (isClosed || goesOn)), !isAsked else {
            return nil
        }
        if speaks, !sentence.isQuestion, let next = sentence.key(at: end),
            TalkWords.spokenOf.contains(next)
        {
            return nil
        }
        let isClear = isGreeted || speaks
        if own == nil, shown != nil {
            let next =
                said.indices.contains(place.index + 1) ? said[place.index + 1].sentence.keys : []
            guard isClear, next.first.map({ TalkWords.others.contains($0) }) != true,
                !next.prefix(4).contains(where: { TalkWords.heOrShe.contains($0) }),
                !keys.dropFirst(stop).contains(where: { TalkWords.others.contains($0) }),
                sentence.key(at: stop).map({ TalkWords.articles.contains($0) }) != true
            else { return nil }
            if let name, calls(name.form, after: place) { return nil }
        }
        let isNamed = own?.first == "my"
        let word = sentence.words[start]
        if name == nil {
            guard InvitedNames.isStranger(word), isNamed || (isGreeted && own == nil) else {
                return nil
            }
        }
        let form = name?.form ?? [word.key]
        if InvitedNames.isWord(form), !(word.isCapital && (isClear || isNamed)) { return nil }
        add(
            form, to: place.speaker, weight: Self.certain, .introduced, place,
            first..<end, naming: start..<stop)
        return start
    }

    private func calls(_ form: InvitedNames.Form, after place: Place) -> Bool {
        let all: [TalkTurn.Said] = turns[place.turn...]
            .filter { $0.voice == place.speaker }.flatMap(\.said)
        return all.dropFirst(place.index + 1).contains { later in
            names.found(in: later.sentence).contains { name in
                names.isShared(name.form, form)
                    && Self.shape(of: name, in: later.sentence) != nil
            }
        }
    }

    private mutating func address(_ place: Place, besides own: Int?) {
        let sentence = place.said.sentence
        let isAlone = isAlone(in: sentence)
        let found = names.found(in: sentence).filter { $0.start != own }
        var spots: [(name: InvitedNames.Found, shape: Shape)] = []
        for name in found {
            var shape: Shape?
            if !Self.isListed(name, among: found, in: sentence) {
                shape = Self.shape(of: name, in: sentence)
                if shape == nil, Self.isHanded(name, in: sentence) { shape = .handed }
            }
            let isCalled = shape != nil && shape != .handed
            if isCalled { deny(name.form, by: place.speaker, weight: Self.clear) }
            let isGuess = shape.map { Self.isGuess(name, $0, in: sentence, isAlone: isAlone) }
            if !name.isWord, !isCalled || isGuess == true {
                speakOf(name.form, then: sentence.keys.dropFirst(name.stop).prefix(4), place)
            }
            if let shape, place.speaker == .you || !names.isYours(name.form) {
                spots.append((name, shape))
            }
        }
        for (index, key) in sentence.keys.enumerated() where key.hasSuffix("'s") {
            let form = [String(key.dropLast(2))]
            if !InvitedNames.isWord(form) {
                speakOf(
                    form, then: ["is"] + Array(sentence.keys.dropFirst(index + 1).prefix(3)),
                    place)
            }
        }
        if found.isEmpty, own == nil { hearStranger(place) }
        if spots.count == 1 { read(spots[0].name, spots[0].shape, place) }
    }

    // ADR 0017 D70
    private mutating func read(_ name: InvitedNames.Found, _ shape: Shape, _ place: Place) {
        let sentence = place.said.sentence
        let lead = sentence.keys.prefix(name.start)
        let rest = sentence.keys.dropFirst(name.stop)
        let isThanksAfter = TalkWords.thanks.contains { rest.starts(with: $0) }
        if sentence.isQuestion, TalkWords.hold(lead, any: TalkWords.identity) { return }
        let isAsked =
            shape == .handed || TalkWords.hold(lead, any: TalkWords.handoffs)
            || TalkWords.hold(rest.prefix(6), any: TalkWords.handoffs)
            || (sentence.isQuestion && (shape != .inside || rest.count <= Self.questionTail))
        if isAsked {
            guard !name.isWord || sentence.keys.contains(where: { TalkWords.you.contains($0) }),
                let next = answer(to: place)
            else { return }
            let isClear =
                next.isSure
                && !Self.isGuess(name, shape, in: sentence, isAlone: isAlone(in: sentence))
            let span = shape == .leading ? name.start..<sentence.keys.count : 0..<name.stop
            add(
                name.form, to: next.voice, weight: isClear ? Self.clear : Self.weak, .asked,
                place, span, naming: name.span)
        } else if Self.greets(lead) {
            guard let next = answer(to: place) else { return }
            add(
                name.form, to: next.voice, weight: Self.weak, .greeted, place, 0..<name.stop,
                naming: name.span)
        } else if Self.credits(lead, name.isWord)
            || isThanksAfter || TalkWords.hold(rest.prefix(4), any: TalkWords.credit)
        {
            guard place.said.before <= Self.opening, !partsWays(place),
                let last = neighbour(of: place.turn, by: -1),
                !turns[last.turn].said.contains(where: { Self.isGoodbye($0.sentence) })
            else { return }
            let isThanks = isThanksAfter || TalkWords.hold(lead, any: TalkWords.thanks)
            let isClear =
                last.isSure && sentence.ends(at: name.stop - 1)
                && !Self.isForSomething(Array(lead) + Array(rest))
                && !(isThanks && isRemark(last.turn, before: place.speaker))
            let stop =
                Self.credits(lead, name.isWord)
                ? name.stop : min(name.stop + 4, sentence.keys.count)
            add(
                name.form, to: last.voice, weight: isClear ? Self.clear : Self.weak, .thanked,
                place, 0..<stop, naming: name.span)
        }
    }

    // ADR 0017 D71
    private mutating func hearStranger(_ place: Place) {
        let sentence = place.said.sentence
        let keys = sentence.keys
        guard keys.count > 1 else { return }
        if sentence.isQuestion {
            let isLast = sentence.ends(at: keys.count - 2)
            let index = isLast ? keys.count - 1 : TalkWords.opening(keys, from: 0)
            guard index > 0, index < keys.count, sentence.ends(at: index),
                InvitedNames.isStranger(sentence.words[index]), let next = answer(to: place)
            else { return }
            add(
                [keys[index]], to: next.voice, weight: Self.clear, .asked, place, 0..<index + 1,
                naming: index..<index + 1)
        } else if let thanks = TalkWords.thanks.first(where: { keys.starts(with: $0) }),
            place.said.before <= Self.opening
        {
            let index = thanks.count
            guard index < keys.count, InvitedNames.isStranger(sentence.words[index]),
                let last = neighbour(of: place.turn, by: -1)
            else { return }
            add(
                [keys[index]], to: last.voice, weight: Self.clear, .thanked, place, 0..<index + 1,
                naming: index..<index + 1)
        }
    }

    private mutating func add(
        _ form: InvitedNames.Form, to voice: MeetingTalk.Voice, weight: Int, _ kind: NameClue.Kind,
        _ place: Place, _ span: Range<Int>, naming name: Range<Int>
    ) {
        guard case .speaker(let id) = voice else { return }
        points.append(
            Point(
                names: names.candidates(for: form, of: id), voice: id, weight: weight,
                clue: NameClue(
                    kind: kind, line: place.said.line.id,
                    words: place.said.quote(span, naming: name), speaker: place.speaker)))
    }

    private mutating func deny(
        _ form: InvitedNames.Form, by voice: MeetingTalk.Voice, weight: Int
    ) {
        guard case .speaker(let id) = voice, let person = names.onlyPerson(called: form) else {
            return
        }
        denials[Denial(voice: id, person: person), default: 0] += weight
    }

    // ADR 0017 D71
    private mutating func speakOf(
        _ form: InvitedNames.Form, then after: some Collection<String>, _ place: Place
    ) {
        guard let person = names.onlyPerson(called: form) else { return }
        deny(form, by: place.speaker, weight: Self.weak)
        var isAway = TalkWords.hold(after, any: TalkWords.away) || after.contains("leave")
        if place.said.sentence.isQuestion, place.index == turns[place.turn].said.count - 1,
            turns.indices.contains(place.turn + 1),
            let reply = turns[place.turn + 1].said.first?.sentence.keys.first
        {
            isAway = isAway || TalkWords.denying.contains(reply)
        }
        if isAway { away.insert(person) }
    }

    private func answer(to place: Place) -> (voice: MeetingTalk.Voice, isSure: Bool)? {
        let after = turns[place.turn].words - place.said.before - place.said.sentence.keys.count
        guard after <= Self.opening, !movesOn(after: place),
            let next = neighbour(of: place.turn, by: 1),
            let reply = turns[next.turn].said.first?.sentence.keys
        else { return nil }
        let heard = reply.filter { !TalkWords.openers.contains($0) }.prefix(6)
        guard !heard.contains(where: { TalkWords.heOrShe.contains($0) }),
            !heard.prefix(4).contains(where: { TalkWords.thirdPersons.contains($0) }),
            !TalkWords.away.contains(where: { heard.starts(with: $0) }),
            !TalkWords.hold(reply, any: TalkWords.interrupts)
        else { return nil }
        return (voice: next.voice, isSure: next.isSure)
    }

    private func isAlone(in sentence: TalkSentence) -> Bool {
        names.found(in: sentence).count < 2
    }

    private func movesOn(after place: Place) -> Bool {
        let isOnly = isAlone(in: place.said.sentence)
        return turns[place.turn].said.dropFirst(place.index + 1).contains { later in
            let keys = later.sentence.keys
            let start = keys.dropFirst(TalkWords.opening(keys, from: 0)).prefix(3)
            return (isOnly && keys.contains { TalkWords.heOrShe.contains($0) })
                || TalkWords.hold(keys, any: TalkWords.movingOn)
                || (later.sentence.isQuestion && start.contains { TalkWords.anyone.contains($0) })
        }
    }

    // ADR 0017 D70
    private func isRemark(_ turn: Int, before speaker: MeetingTalk.Voice) -> Bool {
        guard turns[turn].words <= Self.longestRemark,
            let last = turns[..<turn].last(where: { !$0.isAcknowledgement })
        else { return false }
        return last.voice != speaker && last.voice != turns[turn].voice
            && turns[turn].start - last.end <= TalkTurn.near
    }

    private func neighbour(
        of turn: Int, by step: Int
    ) -> (turn: Int, voice: MeetingTalk.Voice, isSure: Bool)? {
        let speaker = turns[turn].voice
        var at = turn + step
        var isSure = true
        while turns.indices.contains(at) {
            let gap = turns[max(at, at - step)].start - turns[min(at, at - step)].end
            guard let voice = turns[at].voice, gap <= TalkTurn.near else { return nil }
            let beyond = turns.indices.contains(at + step) ? turns[at + step] : nil
            let isHeard = beyond.map { $0.voice == speaker || $0.voice == voice } ?? true
            if isHeard || !turns[at].isAcknowledgement {
                return voice == speaker ? nil : (turn: at, voice: voice, isSure: isSure)
            }
            isSure = false
            at += step
        }
        return nil
    }

    private func partsWays(_ place: Place) -> Bool {
        let said = turns[place.turn].said
        let near = said[max(place.index - 1, 0)..<min(place.index + 2, said.count)]
        return near.contains { said in
            Self.isGoodbye(said.sentence)
                || said.sentence.keys.contains { TalkWords.farewells.contains($0) }
        }
    }
}
