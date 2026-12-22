import Foundation
import SwiftUI

// ADR 0011 D410
nonisolated struct LineFinder: Sendable {
    let words: [String]

    static let small: Set<String> = [
        "a", "an", "the", "and", "or", "of", "to", "in", "on", "at", "is", "it", "was", "were",
        "did", "do", "does", "what", "when", "who", "where", "which", "how", "i", "we", "you",
        "they", "about", "for", "with", "that", "this", "me", "my", "say", "said", "says", "tell",
        "told", "find", "show", "anyone", "anybody", "ask", "asked", "talk", "talked", "again",
    ]

    init(_ query: String) {
        let all = Self.words(of: query)
        let telling = all.filter { !Self.small.contains($0) }
        words = telling.isEmpty ? all : telling
    }

    // ADR 0011 D410
    static let unstored: Set<String> = ["you", "them", "speaker"]

    // ADR 0011 D410
    var sought: [String] {
        words.filter { !Self.unstored.contains($0) && !$0.allSatisfy(\.isNumber) }.map(Self.stem)
    }

    static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func stem(_ word: String) -> String {
        for ending in ["ing", "ed", "es", "s"]
        where word.hasSuffix(ending) && word.count - ending.count >= 3 {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    func matches(_ text: String, by speaker: String?) -> Bool {
        guard !words.isEmpty else { return false }
        let said = Self.words(of: text)
        let name = Set(speaker.map(Self.words) ?? [])
        var hears = false
        for word in words {
            if name.contains(word) { continue }
            let stem = Self.stem(word)
            guard said.contains(where: { $0.hasPrefix(stem) }) else { return false }
            hears = true
        }
        return hears
    }

    func hits(in days: [LineDay]) -> [LineHit] {
        days.flatMap { day in
            let talks = day.talks.filter { matches($0.finalText, by: "You") }.map {
                LineHit(
                    spot: .talk($0.id), day: AppClock.calendar.startOfDay(for: $0.startedAt),
                    at: $0.startedAt,
                    who: "You, in \($0.appLabel)", before: nil, text: $0.finalText)
            }
            let calls = day.calls.flatMap { call in
                call.turns.indices.compactMap { index -> LineHit? in
                    let turn = call.turns[index]
                    guard matches(turn.text, by: call.name(of: turn)) else { return nil }
                    let before = index > 0 ? call.turns[index - 1] : nil
                    return LineHit(
                        spot: .turn(call.id, turn.id),
                        day: AppClock.calendar.startOfDay(for: call.start), at: call.when(turn),
                        who: "\(call.name(of: turn)), in \(call.title)",
                        before: before.map { "\(call.name(of: $0)): \($0.text)" }, text: turn.text)
                }
            }
            return talks + calls
        }
        .sorted { $0.at > $1.at }
    }

    @MainActor func marked(_ text: String) -> AttributedString {
        var marked = AttributedString(text)
        let stems = words.map(Self.stem)
        for range in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map({
            $0.startIndex..<$0.endIndex
        }) {
            let word = Self.words(of: String(text[range])).first ?? ""
            guard stems.contains(where: word.hasPrefix),
                let start = AttributedString.Index(range.lowerBound, within: marked),
                let end = AttributedString.Index(range.upperBound, within: marked)
            else { continue }
            marked[start..<end].backgroundColor = Brand.Color.picked
        }
        return marked
    }
}
