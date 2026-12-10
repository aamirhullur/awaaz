import AwaazStore

// ADR 0017 D55
nonisolated enum SpeakerNameOrder {
    static let sources: [MeetingSpeakerRecord.NameSource] = [
        .person, .meet, .calendar, .voiceprint,
    ]

    static func first(
        _ names: [MeetingSpeakerRecord.NameSource: String]
    ) -> (name: String, source: MeetingSpeakerRecord.NameSource)? {
        for source in sources {
            if let name = names[source] { return (name, source) }
        }
        return nil
    }
}
