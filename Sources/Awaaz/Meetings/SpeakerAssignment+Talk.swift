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
}
