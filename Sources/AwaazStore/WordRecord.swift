import Foundation

/// A dictionary word with where it came from.
public struct WordRecord: Sendable, Equatable, Codable {
    public var word: String
    /// Who added it; nil for a word saved before Awaaz kept track.
    public var origin: ReplacementOrigin?
    /// What the engine heard where a fix wrote the word, which never learn pairs it with.
    public var heard: String?
    /// When it was added; nil for a word saved before Awaaz kept track.
    public var createdAt: Date?
    /// The app the fix that added a learned word was made in.
    public var appBundleID: String?
    public var appName: String?
    /// The take whose fix added a learned word.
    public var takeID: UUID?
}
