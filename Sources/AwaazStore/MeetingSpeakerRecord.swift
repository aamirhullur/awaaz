import Foundation

/// One voice in a meeting; its lines point at it, so a new name reaches every one of them.
public struct MeetingSpeakerRecord: Sendable, Equatable, Codable, Identifiable {
    /// Where a speaker's name came from.
    public enum NameSource: String, Sendable, Codable {
        /// The person's own microphone, the You track.
        case you
        /// Google Meet showed that name speaking.
        case meet
        /// A saved voiceprint matched the voice.
        case voiceprint
        /// The person typed it.
        case person
        // ADR 0011 D398
        /// The person took the name a voiceprint offered, which teaches as a typed name does.
        case accepted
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

    /// Creates a record.
    public init(
        id: UUID = UUID(), label: Int, name: String? = nil, nameSource: NameSource? = nil,
        voiceprintID: UUID? = nil, voice: [Float]? = nil, speech: TimeInterval? = nil
    ) {
        self.id = id
        self.label = label
        self.name = name
        self.nameSource = nameSource
        self.voiceprintID = voiceprintID
        self.voice = voice
        self.speech = speech
    }

    // ADR 0007 D114
    private enum CodingKeys: String, CodingKey {
        case id, label, name, nameSource, voiceprintID
    }
}
