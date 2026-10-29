import AwaazCore
import Foundation

/// Who made a replacement.
public enum ReplacementOrigin: String, Sendable, Codable {
    /// The person typed it: Fix a word, the Dictionary page, or an import of a typed rule.
    case typed
    /// Awaaz learned it from a fix the person made where the text landed.
    case learned
}

/// A replacement with where it came from and how it has fared since.
public struct ReplacementRecord: Sendable, Equatable, Codable {
    public var replacement: Replacement
    public var origin: ReplacementOrigin
    /// When the rule was added; nil for one saved before Awaaz kept track.
    public var createdAt: Date?
    /// The app the fix that taught a learned rule was made in.
    public var appBundleID: String?
    public var appName: String?
    /// The take whose fix taught a learned rule.
    public var takeID: UUID?
    /// How many times the rule changed a take's text.
    public var firedCount: Int
    public var lastFiredAt: Date?
    /// How many times the person changed what the rule wrote back.
    public var timesReverted: Int
    /// What a learned rule wrote before a later fix taught it another spelling, which undo puts
    /// back.
    public var previousWritten: String?

    /// Creates a record.
    public init(
        replacement: Replacement, origin: ReplacementOrigin, createdAt: Date? = nil,
        appBundleID: String? = nil, appName: String? = nil, takeID: UUID? = nil,
        firedCount: Int = 0, lastFiredAt: Date? = nil, timesReverted: Int = 0,
        previousWritten: String? = nil
    ) {
        self.replacement = replacement
        self.origin = origin
        self.createdAt = createdAt
        self.appBundleID = appBundleID
        self.appName = appName
        self.takeID = takeID
        self.firedCount = firedCount
        self.lastFiredAt = lastFiredAt
        self.timesReverted = timesReverted
        self.previousWritten = previousWritten
    }

    /// Whether the dictionary matcher may use the rule's written side for near misses: always
    /// for a typed rule, and for a learned one until the person has changed its output back. A
    /// learned word reaching near misses at once is the point of learning it: Parakeet wrote
    /// Vercel as "vercell", "versell" and "versal" in three takes (2026-10-04), and a rule per
    /// spelling fixed none of the next. Common words like "Edna" stay out of its reach anyway.
    public var feedsMatcher: Bool {
        origin == .typed || timesReverted == 0
    }
}
