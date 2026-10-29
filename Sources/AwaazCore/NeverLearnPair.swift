import Foundation

/// A heard and written pair that learning from fixes never turns into a rule again: the person
/// removed the learned rule on the Dictionary page, or undid it twice. A replacement they add by
/// hand for the same pair clears it. Both sides are stored as `Replacement.key` gives them.
public struct NeverLearnPair: Sendable, Hashable, Codable {
    /// The heard side, normalised.
    public var heard: String
    /// The written side, normalised.
    public var written: String
    public var reason: NeverLearnReason
    /// When the pair was added; nil in a file that did not say.
    public var at: Date?

    /// Creates a pair, normalising both sides.
    public init(
        heard: String, written: String, reason: NeverLearnReason = .removed, at: Date? = nil
    ) {
        self.heard = Replacement.key(heard)
        self.written = Replacement.key(written)
        self.reason = reason
        self.at = at
    }

    /// Whether a candidate rule from `heard` to `written` is this pair.
    public func matches(heard: String, written: String) -> Bool {
        self.heard == Replacement.key(heard) && self.written == Replacement.key(written)
    }

    private enum CodingKeys: String, CodingKey {
        case heard
        case written
        case reason
        case at
    }

    /// Decodes a pair; a missing or unknown reason reads as `removed`, so a file from a newer
    /// build still imports.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            heard: try container.decode(String.self, forKey: .heard),
            written: try container.decode(String.self, forKey: .written),
            reason: (try container.decodeIfPresent(String.self, forKey: .reason))
                .flatMap(NeverLearnReason.init(rawValue:)) ?? .removed,
            at: try container.decodeIfPresent(Date.self, forKey: .at))
    }
}

/// Why a pair is never learned.
public enum NeverLearnReason: String, Sendable, Hashable, Codable {
    /// The person removed the learned rule on the Dictionary page.
    case removed
    /// The person undid the same learned rule twice.
    case undoneTwice
}
