import AwaazCore
import Foundation
import Testing

@testable import AwaazMeetings

// ADR 0017 D57
struct TalkCase: Sendable, CustomTestStringConvertible {
    struct Answer: Equatable, Sendable {
        let names: [String]
        let kind: NameClue.Kind
        let line: Int64
        let words: String

        init(_ names: String..., by kind: NameClue.Kind, line: Int64, _ words: String) {
            self.names = names
            self.kind = kind
            self.line = line
            self.words = words
        }

        init(_ suggestions: [NameSuggestion], _ clue: NameClue) {
            names = suggestions.map(\.name)
            kind = clue.kind
            line = clue.line
            words = clue.words
        }
    }

    let testDescription: String
    let you: String
    let invited: [String]
    let lines: [MeetingTalk.Line]
    let answers: [Character: Answer]
    let given: [Character: String]
    let declined: Set<String>
    let dictionary: [Replacement]
    let isWhole: Bool

    init(
        _ name: String, you: String = "Ines Okafor", invited: [String], talk: [String],
        answers: [Character: Answer] = [:], given: [Character: String] = [:],
        declined: Set<String> = [], dictionary: [Replacement] = [], isWhole: Bool = true,
        waits: [Int: Double] = [:]
    ) {
        testDescription = name
        self.you = you
        self.invited = invited
        self.answers = answers
        self.given = given
        self.declined = declined
        self.dictionary = dictionary
        self.isWhole = isWhole
        var lines: [MeetingTalk.Line] = []
        for (index, said) in talk.enumerated() {
            let text = String(said.dropFirst(3))
            let start = (lines.last?.end ?? 0) + (waits[index + 1] ?? 0.4)
            let length = max(0.4, Double(text.split(separator: " ").count) / 2.6)
            lines.append(
                MeetingTalk.Line(
                    id: Int64(index + 1), voice: said.first.map(Self.voice), start: start,
                    end: start + length, text: text))
        }
        self.lines = lines
    }

    var voices: Set<Character> {
        Set(lines.compactMap { $0.voice.flatMap(Self.letter) })
    }

    var suggestions: [UUID: [NameSuggestion]] {
        MeetingTalk(
            lines,
            invited: InviteList(
                you: you,
                people: invited.map {
                    InviteList.Person(name: $0, declined: declined.contains($0))
                }, isWhole: isWhole),
            named: Dictionary(uniqueKeysWithValues: given.map { (Self.id($0.key), $0.value) }),
            dictionary: dictionary
        ).suggestions
    }

    var heard: [Character: Answer] {
        var heard: [Character: Answer] = [:]
        for (id, offered) in suggestions {
            guard let voice = Self.letter(.speaker(id)), let clue = offered.first?.clue else {
                continue
            }
            heard[voice] = Answer(offered, clue)
        }
        return heard
    }

    private static func voice(_ letter: Character) -> MeetingTalk.Voice {
        letter == "Y" ? .you : .speaker(id(letter))
    }

    private static func letter(_ voice: MeetingTalk.Voice) -> Character? {
        guard case .speaker(let id) = voice else { return nil }
        return Character(UnicodeScalar(id.uuid.15))
    }

    private static func id(_ letter: Character) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, letter.asciiValue ?? 0))
    }
}
