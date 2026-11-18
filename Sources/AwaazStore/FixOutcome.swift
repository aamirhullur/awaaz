import Foundation

/// What a fix to a take's paste did, kept for the line under the take's text on the Takes page
/// : a word learned with no notice, an everyday word
/// that was not made a rule, or a learned rule removed for being changed back.
public struct FixOutcome: Sendable, Equatable, Codable {
    /// What the fix did.
    public enum Kind: String, Sendable, Codable {
        /// A rule was learned, `spoken` written as `written`.
        case learned
        /// The heard words, `spoken`, are everyday English, so no rule: `written` was added as a
        /// dictionary word.
        case addedWord
        /// A side has a digit, so no rule: `written` was added as a dictionary word for the
        /// heard words, `spoken`.
        case addedDigitWord
        /// Both sides are everyday English, so nothing was learned.
        case everydayWords
        /// The learned rule `spoken` to `written` was changed back `reverts` times, and removed.
        case ruleRemoved
    }

    /// The take whose paste was fixed.
    public var takeID: UUID
    public var kind: Kind
    /// The words as pasted, which the line refers to, and what the person wrote over them.
    public var pasted: String
    public var typed: String
    /// The rule's sides, or the heard words and the word added; nil when the kind has none.
    public var spoken: String?
    public var written: String?
    /// Where the pasted words sit in the take's shaped text, in UTF-16 code units; nil when not
    /// known.
    public var range: Range<Int>?
    /// How many times a removed rule had been changed back.
    public var reverts: Int
    /// Whether the notice said so, which a learned rule's line then does not.
    public var noticed: Bool
    /// When the fix was weighed.
    public var at: Date

    /// Creates an outcome.
    public init(
        takeID: UUID, kind: Kind, pasted: String, typed: String, spoken: String? = nil,
        written: String? = nil, range: Range<Int>? = nil, reverts: Int = 0,
        noticed: Bool = false, at: Date = .now
    ) {
        self.takeID = takeID
        self.kind = kind
        self.pasted = pasted
        self.typed = typed
        self.spoken = spoken
        self.written = written
        self.range = range
        self.reverts = reverts
        self.noticed = noticed
        self.at = at
    }
}
