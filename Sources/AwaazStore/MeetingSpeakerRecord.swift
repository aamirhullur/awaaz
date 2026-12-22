import Foundation

/// One voice in a meeting; its lines point at it, so a new name reaches every one of them.
public struct MeetingSpeakerRecord: Sendable, Equatable, Codable, Identifiable {
    /// Where a speaker's name came from.
    public enum NameSource: String, Sendable, Codable {
        /// The person's own microphone, the You track.
        case you
        /// Google Meet showed that name speaking.
        case meet
        // ADR 0017 D55
        /// The call's calendar event invited one other person.
        case calendar
        /// A saved voiceprint matched the voice.
        case voiceprint
        /// The person typed it.
        case person
    }

    public var id: UUID
    /// 1, 2, 3 in the order the voices first spoke, which Speaker 1 shows until it has a name.
    public var label: Int
    public var name: String?
    /// Where the name came from; nil without a name.
    public var nameSource: NameSource?
    /// The saved voiceprint this voice matched or taught; nil without one.
    public var voiceprintID: UUID?
    // ADR 0007 D114
    /// What the voice sounds like, the speaker pass's embedding of it; nil for a speaker no pass heard. Never exported.
    public var voice: [Float]?
    /// Seconds of speech the pass heard from the voice; nil with no voice.
    public var speech: TimeInterval?
    // ADR 0007 D120
    /// The name the talk points at while the voice has none; stored only for a speaker with no name. Never exported.
    public var clue: SpeakerClue?

    /// Creates a record.
    public init(
        id: UUID = UUID(), label: Int, name: String? = nil, nameSource: NameSource? = nil,
        voiceprintID: UUID? = nil, voice: [Float]? = nil, speech: TimeInterval? = nil,
        clue: SpeakerClue? = nil
    ) {
        self.id = id
        self.label = label
        self.name = name
        self.nameSource = nameSource
        self.voiceprintID = voiceprintID
        self.voice = voice
        self.speech = speech
        self.clue = clue
    }

    // ADR 0007 D114
    private enum CodingKeys: String, CodingKey {
        case id, label, name, nameSource, voiceprintID
    }
}
