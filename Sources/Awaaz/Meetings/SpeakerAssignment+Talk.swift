import AwaazCore
import AwaazMeetings
import AwaazStore
import Foundation

// ADR 0017 D72
nonisolated extension SpeakerAssignment {
    func suggestedNames(
        in talk: [MeetingLineRecord], invites: InviteList, dictionary: [Replacement] = []
    ) -> [UUID: [NameSuggestion]] {
        let named = Dictionary(
            uniqueKeysWithValues: speakers.compactMap { speaker in
                speaker.name.map { (speaker.id, $0) }
            })
        return MeetingTalk(
            talk.map { line in
                MeetingTalk.Line(
                    id: line.id,
                    voice: line.track == .you
                        ? .you : lines[line.id].map(MeetingTalk.Voice.speaker),
                    start: line.start, end: line.end, text: line.text)
            }, invited: invites, named: named, dictionary: dictionary
        ).suggestions
    }

    // ADR 0017 D72
    func speakers(asking offered: [UUID: [NameSuggestion]]) -> [MeetingSpeakerRecord] {
        speakers.map { speaker in
            guard let names = offered[speaker.id], names.count == 1 else { return speaker }
            var speaker = speaker
            speaker.clue = SpeakerClue(names[0])
            return speaker
        }
    }
}

nonisolated extension SpeakerClue {
    init(_ suggestion: NameSuggestion) {
        let kind: Kind =
            switch suggestion.clue.kind {
            case .introduced: .introduced
            case .asked: .asked
            case .greeted: .greeted
            case .thanked: .thanked
            case .last: .last
            }
        self.init(
            name: suggestion.name, kind: kind, line: suggestion.clue.line,
            words: suggestion.clue.words)
    }
}
