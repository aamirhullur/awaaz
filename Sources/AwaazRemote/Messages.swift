import Foundation

/// The version of the line protocol every message carries as `v`.
public let remoteProtocolVersion = 1

/// A request a client sends, one JSON line each.
public enum Request: Sendable, Equatable {
    case status
    case transcribe(TranscribeRequest)
    case cancel
}

/// Asks the app to hear the audio file sent with the request as an open file descriptor.
public struct TranscribeRequest: Sendable, Equatable {
    /// A locale identifier such as en-US, or nil for the app's own choice.
    public let locale: String?
    /// True for text with the dictionary, replacements and snippets applied, false for raw text.
    public let shaped: Bool
    /// True to receive update events while the file is heard.
    public let live: Bool

    /// Makes a request; the file goes with it as a descriptor.
    public init(locale: String? = nil, shaped: Bool = true, live: Bool = false) {
        self.locale = locale
        self.shaped = shaped
        self.live = live
    }
}

/// A message the app sends back, one JSON line each.
public enum Event: Sendable, Equatable {
    case status(RemoteStatus)
    case update(TranscriptUpdate)
    case finished(Transcript)
    case failed(TranscribeFailure)
    case rejected(Rejection)
}

/// What the running app reports about itself.
public struct RemoteStatus: Sendable, Equatable {
    /// The app's version, as its bundle shows it.
    public let appVersion: String
    /// Whether the English models can hear now.
    public let english: ModelState
    /// True while a take or another request holds the recognizer.
    public let takeRunning: Bool

    /// Makes a status.
    public init(appVersion: String, english: ModelState, takeRunning: Bool) {
        self.appVersion = appVersion
        self.english = english
        self.takeRunning = takeRunning
    }
}

/// Whether a set of models is loaded.
public enum ModelState: String, Sendable, Codable {
    case ready
    case preparing
    case missing
}

/// Text heard so far: committed text stays, tentative text may still change.
public struct TranscriptUpdate: Sendable, Equatable, Codable {
    /// Text that will not change.
    public let committed: String
    /// Text after the committed text that may still change.
    public let tentative: String

    /// Makes an update.
    public init(committed: String, tentative: String) {
        self.committed = committed
        self.tentative = tentative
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

/// Why a request ended without text.
public enum TranscribeFailure: String, Error, Sendable, Codable {
    case busy
    case modelsPreparing
    case fileUnreadable
    case unsupportedAudio
    /// The app has no speech model on this Mac for the locale asked for.
    case unsupportedLocale
    case off
    case cancelled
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
