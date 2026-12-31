/// A message the app sends back, one JSON line each.
public enum Event: Sendable, Equatable {
    case status(RemoteStatus)
    case update(TranscriptUpdate)
    case finished(Transcript)
    case failed(TranscribeFailure)
    case rejected(Rejection)
    /// One meeting's fields, in a list or ahead of its lines.
    case meeting(MeetingInfo)
    /// One line of the meeting before it.
    case meetingLine(MeetingLine)
    /// A piece of a text answer; the pieces join with nothing between them.
    case text(String)
    /// Ends a read; every event of its answer came before it.
    case done
}

/// What the running app reports about itself.
public struct RemoteStatus: Sendable, Equatable, Codable {
    /// The app's version, as its bundle shows it.
    public let appVersion: String
    /// Whether the English models can hear now.
    public let english: ModelState
    /// True while a request sent now would be answered busy: a take or a request holds the recognizer, a cancelled request is still being put away, or a meeting is ending.
    public let takeRunning: Bool

    /// Makes a status.
    public init(appVersion: String, english: ModelState, takeRunning: Bool) {
        self.appVersion = appVersion
        self.english = english
        self.takeRunning = takeRunning
    }

    enum CodingKeys: String, CodingKey {
        case appVersion = "app"
        case english
        case takeRunning = "take"
    }
}

/// Whether a set of models is loaded.
public enum ModelState: String, Sendable, Codable {
    case ready
    case preparing
    case missing
}

/// The text heard so far; a later update may change any of it.
public struct TranscriptUpdate: Sendable, Equatable, Codable {
    /// Everything heard so far, replacing the text of the update before it.
    public let text: String

    /// Makes an update.
    public init(text: String) {
        self.text = text
    }
}

/// The final text of a request.
public struct Transcript: Sendable, Equatable {
    /// The text, shaped or raw as the request asked.
    public let text: String
    /// How much audio was heard.
    public let heard: Duration
    /// The engine that heard it.
    public let engine: Engine

    /// Makes a transcript.
    public init(text: String, heard: Duration, engine: Engine) {
        self.text = text
        self.heard = heard
        self.engine = engine
    }
}

/// The recognizer that heard a request.
public enum Engine: String, Sendable, Codable {
    case parakeet
    case apple
}

/// Why a request ended without its answer.
public enum TranscribeFailure: String, Error, Sendable, Codable {
    case busy
    case modelsPreparing
    case fileUnreadable
    case unsupportedAudio
    /// The app has no speech model on this Mac for the locale asked for.
    case unsupportedLocale
    /// The file is longer than the app hears in one request.
    case tooLong
    case off
    /// The meeting asked for is not in the store.
    case notFound
    case cancelled
    /// The speech engine got stuck on this request or an earlier take or request; reopening Awaaz frees it.
    case stuck
    case `internal`
}

/// Why a line was refused before it became a request.
public enum Rejection: String, Error, Sendable, Codable {
    case unreadableLine
    case newerProtocol
    case lineTooLong
    /// A transcribe line came without exactly one open file descriptor.
    case noFile
}
