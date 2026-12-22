import Foundation

// ADR 0017 D71
extension TalkClues {
    private struct Offer {
        let person: Int
        let clue: NameClue
    }

    static let least = 2
    static let lead = 2
    static let lastVoiceWords = 15

    var suggestions: [UUID: [NameSuggestion]] {
        let tally = tallied()
        var offers: [UUID: [Offer]] = [:]
        for voice in words.keys where !names.named.contains(voice) {
            offers[voice] = offer(to: voice, from: tally)
        }
        if let (voice, offer) = lastLeft(offers, tally) { offers[voice] = [offer] }
        return offers.mapValues { offers in
            offers.map { NameSuggestion(name: names.people[$0.person].name, clue: $0.clue) }
        }
    }

    private typealias Tally = [UUID: [InvitedNames.Candidate: [Int]]]

    private func tallied() -> Tally {
        var tally: Tally = [:]
        for (index, point) in points.enumerated() {
            for name in point.names {
                tally[point.voice, default: [:]][name, default: []].append(index)
            }
        }
        return tally
    }

    private func score(_ points: [Int]?) -> Int {
        (points ?? []).reduce(0) { $0 + self.points[$1].weight }
    }

    private static func isAhead(_ score: Int, of rival: Int) -> Bool {
        score - rival >= lead && score >= 2 * rival
    }

    private func offer(to voice: UUID, from tally: Tally) -> [Offer]? {
        guard let heard = tally[voice] else { return nil }
        let scores = heard.mapValues { score($0) }
        let top = scores.values.max() ?? 0
        let next = scores.values.filter { $0 < top }.max() ?? 0
        let best = scores.keys.filter { scores[$0] == top }
        let reasons = Set(best.compactMap { heard[$0] })
        guard top >= Self.least, Self.isAhead(top, of: next), best.count <= 2,
            reasons.count == 1, let reason = reasons.first,
            let clue = reason.map({ points[$0] }).max(by: {
                ($0.weight, -$0.names.count) < ($1.weight, -$1.names.count)
            })?.clue
        else { return nil }
        let people = best.compactMap { name -> Int? in
            guard case .invited(let person) = name, names.isFree(person) else { return nil }
            let others = tally.filter { $0.key != voice }.map { score($0.value[name]) }
            let denied = denials[Denial(voice: voice, person: person)] ?? 0
            return Self.isAhead(top, of: max(others.max() ?? 0, denied)) ? person : nil
        }
        guard people.count == best.count else { return nil }
        return people.sorted().map { Offer(person: $0, clue: clue) }
    }

    private func lastLeft(
        _ offers: [UUID: [Offer]], _ tally: Tally
    ) -> (voice: UUID, offer: Offer)? {
        let silent = words.keys.filter { offers[$0] == nil && !names.named.contains($0) }
        let given = offers.values.flatMap(\.self)
        let held = Set(given.map(\.person))
        let left = names.people.indices.filter { names.isFree($0) && !held.contains($0) }
        guard names.isWhole, given.count == offers.count, silent.count == 1, left.count == 1,
            let voice = silent.first, let person = left.first,
            words[voice, default: 0] >= Self.lastVoiceWords, !away.contains(person),
            denials[Denial(voice: voice, person: person)] == nil,
            (tally[voice] ?? [:]).keys.allSatisfy({ $0 == .invited(person) })
        else { return nil }
        let settled = points.filter { point in
            point.names.contains { names.holds($0, for: point.voice) }
        }
        let shown = given.map(\.clue) + settled.map(\.clue)
        guard
            let fits = shown.min(by: { ($0.line, $0.words) < ($1.line, $1.words) })
        else { return nil }
        let clue = NameClue(
            kind: .last, line: fits.line, words: fits.words, speaker: fits.speaker)
        return (voice: voice, offer: Offer(person: person, clue: clue))
    }
}
