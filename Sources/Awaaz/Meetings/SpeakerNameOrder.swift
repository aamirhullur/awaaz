import AwaazMeetings
import AwaazStore

// ADR 0017 D55
nonisolated enum SpeakerNameOrder {
    static let sources: [MeetingSpeakerRecord.NameSource] = [
        .person, .meet, .voiceprint, .calendar,
    ]

    static func first(
        _ names: [MeetingSpeakerRecord.NameSource: String]
    ) -> (name: String, source: MeetingSpeakerRecord.NameSource)? {
        for source in sources {
            if let name = names[source] { return (name, source) }
        }
        return nil
    }

    static func invited(_ invited: String?, meet: MeetSignals?) -> String? {
        let others = meet?.everyone.filter { $0 != MeetingConversation.you } ?? []
        return others.count <= 1 ? invited : nil
    }
}
