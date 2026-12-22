import AwaazCore
import Foundation

// ADR 0017 D57
/// What was said in a meeting and by which voice, read for the names the talk itself gives the voices that have none.
public struct MeetingTalk: Sendable {
    /// Whose voice said a line.
    public enum Voice: Hashable, Sendable {
        /// The person, on their own microphone.
        case you
        /// A voice of the call, as the speaker pass sorted it.
        case speaker(UUID)
    }

    /// One line of the meeting.
    public struct Line: Sendable, Equatable {
        public let id: Int64
        /// Nil when no voice covers the line.
        public let voice: Voice?
        /// Seconds from the meeting's start.
        public let start: Double
        public let end: Double
        public let text: String

        /// Creates a line.
        public init(id: Int64, voice: Voice?, start: Double, end: Double, text: String) {
            self.id = id
            self.voice = voice
            self.start = start
            self.end = end
            self.text = text
        }
    }

    private let clues: TalkClues

    /// Reads `lines` for the names of the people `invited`; `named` are the voices that have a name, and `dictionary` the person's spellings.
    public init(
        _ lines: [Line], invited: InviteList, named: [UUID: String] = [:],
        dictionary: [Replacement] = []
    ) {
        clues = TalkClues(
            TalkTurn.turns(of: lines),
            names: InvitedNames(invited, named: named, dictionary: dictionary))
    }

    /// A name for each unnamed voice the talk points at clearly, or two when it is one of two people; a voice in doubt is left out.
    public var suggestions: [UUID: [NameSuggestion]] { clues.suggestions }
}

/// A name a voice may have, and why.
public struct NameSuggestion: Sendable, Equatable {
    /// The name as the calendar gives it.
    public let name: String
    public let clue: NameClue
}

/// The words of a meeting that say who a voice is.
public struct NameClue: Sendable, Equatable {
    /// How the words say it.
    public enum Kind: Sendable {
        /// The voice said its own name.
        case introduced
        /// Someone asked for the person by name and the voice answered.
        case asked
        /// Someone greeted the person by name and the voice spoke next.
        case greeted
        /// Someone thanked or agreed with the person by name as the voice stopped.
        case thanked
        /// Everyone else invited has a named voice, and this voice and person are the only ones left; the words are another voice's, and show the invite fits the call.
        case last
    }

    public let kind: Kind
    /// The line the words are in.
    public let line: Int64
    /// The words as the line has them, the name among them, with "..." where a long sentence was cut.
    public let words: String
    public let speaker: MeetingTalk.Voice
}
