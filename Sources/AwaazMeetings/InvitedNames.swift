import AwaazCore
import Foundation

// ADR 0017 D59
struct InvitedNames: Sendable {
    typealias Form = [String]

    enum Candidate: Hashable, Sendable {
        case invited(Int)
        case stranger(Form)
    }

    struct Found: Sendable {
        let start: Int
        let stop: Int
        let form: Form

        var isWord: Bool { InvitedNames.isWord(form) }
        var span: Range<Int> { start..<stop }
    }

    let people: [InviteList.Person]
    let named: Set<UUID>
    private(set) var isWhole: Bool
    private let yours: Set<Form>
    private let forms: [Form: [Int]]
    private let shortened: Set<Form>
    private let longest: Int
    private var taken: [Int: Set<UUID>] = [:]

    init(_ invites: InviteList, named: [UUID: String], dictionary: [Replacement]) {
        let rules = dictionary.map {
            (
                spoken: Self.parts(of: $0.spoken).flatMap(\.self),
                written: Self.parts(of: $0.written).flatMap(\.self)
            )
        }
        var forms: [Form: [Int]] = [:]
        for (index, person) in invites.people.enumerated() {
            var own = Self.forms(of: person.name)
            for rule in rules {
                if own.contains(rule.written) {
                    own.append(rule.spoken)
                } else if own.contains(rule.spoken) {
                    own.append(rule.written)
                }
            }
            for form in own where Self.isHeard(form) && forms[form]?.contains(index) != true {
                forms[form, default: []].append(index)
            }
        }
        let firsts = invites.people.map { Self.parts(of: $0.name).first ?? [] }
        for (form, who) in forms {
            forms[form] =
                who
                + firsts.indices.filter {
                    !who.contains($0) && Self.isShort(form, for: firsts[$0])
                }
        }
        var shorts: [Form: [Int]] = [:]
        for (index, person) in invites.people.enumerated() {
            for form in Self.shorts(of: person.name)
            where forms[form] == nil && Self.isHeard(form) {
                shorts[form, default: []].append(index)
            }
        }
        shorts = shorts.filter { $0.value.count == 1 }
        people = invites.people
        isWhole = invites.isWhole
        yours = Set(invites.you.map { Self.forms(of: $0) + Self.shorts(of: $0) } ?? [])
        longest = forms.keys.map(\.count).max() ?? 0
        shortened = Set(shorts.keys)
        self.forms = forms.merging(shorts) { whole, _ in whole }
        self.named = Set(named.keys)
        for (voice, name) in named {
            let who = indices(of: name)
            if who.count != 1 { isWhole = false }
            for index in who { taken[index, default: []].insert(voice) }
        }
    }

    func isTaken(_ person: Int) -> Bool { taken[person] != nil }

    func isFree(_ person: Int) -> Bool { !people[person].declined && !isTaken(person) }

    func isYours(_ form: Form) -> Bool { yours.contains(form) }

    func isShared(_ one: Form, _ other: Form) -> Bool {
        (forms[one] ?? []).contains { forms[other]?.contains($0) == true }
    }

    func holds(_ candidate: Candidate, for voice: UUID) -> Bool {
        guard case .invited(let person) = candidate else { return false }
        return taken[person]?.contains(voice) == true
    }

    func onlyPerson(called form: Form) -> Int? {
        guard !isYours(form), let who = forms[form], who.count == 1 else { return nil }
        return who.first
    }

    func candidates(for form: Form, of voice: UUID) -> Set<Candidate> {
        let who = forms[form] ?? []
        guard !who.isEmpty else { return [.stranger(form)] }
        let own = who.filter { taken[$0]?.contains(voice) == true }
        let free = who.filter { isFree($0) }
        let best = own.isEmpty ? (free.isEmpty ? who : free) : own
        return Set(best.map { Candidate.invited($0) })
    }

    func found(in sentence: TalkSentence) -> [Found] {
        let keys = sentence.keys
        var found: [Found] = []
        var start = 0
        while start < keys.count {
            var size = min(longest, keys.count - start)
            while size > 0 {
                let isBroken = (start..<start + size - 1).contains { sentence.words[$0].ends }
                if !isBroken, hears(Array(keys[start..<start + size]), sentence.words[start]) {
                    break
                }
                size -= 1
            }
            if size > 0 {
                let stop = start + size
                found.append(Found(start: start, stop: stop, form: Array(keys[start..<stop])))
            }
            start += max(size, 1)
        }
        return found
    }

    private func hears(_ form: Form, _ word: TalkSentence.Word) -> Bool {
        forms[form] != nil && (word.isCapital || !shortened.contains(form))
    }

    // ADR 0017 D57
    static func isGroup(_ name: String) -> Bool {
        let sides = words(of: name).split(whereSeparator: isBreak)
        let title: Form = (sides.last ?? []).flatMap { TalkSentence.split($0).flatMap(\.keys) }
        return whole(name).contains { TalkWords.groups.contains($0) }
            || (!title.isEmpty && title.allSatisfy { TalkWords.groups.contains($0) })
    }

    private static func isHeard(_ form: Form) -> Bool {
        form.count > 1 || form.first.map { TalkWords.neverNames.contains($0) } == false
    }

    static func isWord(_ form: Form) -> Bool {
        form.count == 1 && TalkWords.alsoWords.contains(form[0])
    }

    static func isStranger(_ word: TalkSentence.Word) -> Bool {
        word.isCapital && word.key.count > 1 && !word.key.contains("'")
            && !TalkWords.neverNames.contains(word.key) && !TalkWords.alsoWords.contains(word.key)
    }

    // ADR 0017 D59
    static func parts(of name: String) -> [Form] {
        var words = Self.words(of: name)
        if let title = words.dropFirst(2).firstIndex(where: isBreak) {
            words.removeSubrange(title...)
        }
        var sides: [[Form]] = []
        for side in words.joined(separator: " ").split(separator: ",") {
            let parts = side.split(whereSeparator: \.isWhitespace)
                .map { TalkSentence.split(String($0)).flatMap(\.keys) }
                .filter { !$0.isEmpty }
            if !parts.isEmpty { sides.append(parts) }
        }
        let named = sides.filter { side in
            !side.allSatisfy { part in TalkWords.credentials.contains(part.joined()) }
        }
        if named.map(\.count).reduce(0, +) > 1 { sides = named }
        if sides.count == 2 { sides.swapAt(0, 1) }
        var parts: [Form] = sides.flatMap(\.self)
        while parts.count > 1, parts[0].count == 1, TalkWords.honorifics.contains(parts[0][0]) {
            parts.removeFirst()
        }
        return parts
    }

    private static func words(of name: String) -> [String] {
        name.replacing(#/\([^)]*\)|\[[^\]]*\]/#, with: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func isBreak(_ word: String) -> Bool {
        word != "&" && word != "+" && TalkSentence.split(word).isEmpty
    }

    static func whole(_ name: String) -> Form { parts(of: name).flatMap(\.self) }

    static func isSame(_ one: [Form], _ other: [Form]) -> Bool {
        guard let first = one.first, let otherFirst = other.first else { return false }
        if one.count == 1 || other.count == 1 {
            return first == otherFirst || isShort(first, for: otherFirst)
                || isShort(otherFirst, for: first)
        }
        let given = first.joined()
        let otherGiven = otherFirst.joined()
        return (given.hasPrefix(otherGiven) || otherGiven.hasPrefix(given))
            && (hasLast(of: one, other) || hasLast(of: other, one))
    }

    private static func hasLast(of short: [Form], _ name: [Form]) -> Bool {
        guard let last = short.last?.last else { return false }
        return name.dropFirst().flatMap(\.self).contains {
            $0 == last || (last.count == 1 && $0.hasPrefix(last))
        }
    }

    static func forms(of name: String) -> [Form] {
        let parts = Self.parts(of: name)
        guard let first = parts.first, let last = parts.last else { return [] }
        let spellings: [Form] = [
            first, parts.flatMap(\.self), parts.count > 1 ? first + last : first,
            parts.prefix(2).flatMap(\.self),
        ]
        var forms: [Form] = []
        for form in spellings where form.joined().count > 1 && !forms.contains(form) {
            forms.append(form)
        }
        return forms
    }

    private static let leastShort = 3
    private static let leastShortened = 3

    private static func shorts(of name: String) -> [Form] {
        guard let first = parts(of: name).first?.first,
            first.count >= leastShort + leastShortened
        else { return [] }
        return (leastShort...first.count - leastShortened).map { [String(first.prefix($0))] }
    }

    private static func isShort(_ short: Form, for long: Form) -> Bool {
        guard short.count == 1, short[0].count >= leastShort, let first = long.first else {
            return false
        }
        return first.hasPrefix(short[0]) && first.count >= short[0].count + leastShortened
    }

    private func indices(of name: String) -> [Int] {
        let parts = Self.parts(of: name)
        guard let first = parts.first else { return [] }
        let whole = Self.whole(name)
        let exact = people.indices.filter { Self.whole(people[$0].name) == whole }
        guard exact.isEmpty else { return exact }
        return people.indices.filter { index in
            let others = Self.parts(of: people[index].name)
            return Self.isSame(parts, others)
                || ((parts.count == 1 || others.count == 1)
                    && forms[first]?.contains(index) == true)
        }
    }
}
