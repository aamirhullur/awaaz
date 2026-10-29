import AwaazCore

/// What the speech and shaping passes learn from the person: dictionary words for recognition
/// bias, deterministic replacements, and spoken snippets, with which replacements were learned
/// from fixes and the pairs never to learn.
public struct Vocabulary: Sendable, Equatable, Codable {
    /// Names, jargon and product terms, fed to the recognizer as bias.
    public var words: [String]
    /// "Say X, write Y" rules applied before any rewriting.
    public var replacements: [Replacement]
    /// Spoken triggers that expand to saved text.
    public var snippets: [Snippet]
    /// The spoken forms of the replacements learned from fixes; every other one was typed.
    public var learned: [String]
    /// The heard and written pairs learning from fixes never turns into a rule again.
    public var neverLearn: [NeverLearnPair]

    /// Creates a vocabulary; everything defaults to empty.
    public init(
        words: [String] = [], replacements: [Replacement] = [], snippets: [Snippet] = [],
        learned: [String] = [], neverLearn: [NeverLearnPair] = []
    ) {
        self.words = words
        self.replacements = replacements
        self.snippets = snippets
        self.learned = learned
        self.neverLearn = neverLearn
    }

    private enum CodingKeys: String, CodingKey {
        case words
        case replacements
        case snippets
        case learned
        case neverLearn
    }

    /// Decodes a vocabulary; a file exported before learning from fixes has no learned
    /// replacements and no pairs never to learn.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            words: try container.decode([String].self, forKey: .words),
            replacements: try container.decode([Replacement].self, forKey: .replacements),
            snippets: try container.decode([Snippet].self, forKey: .snippets),
            learned: try container.decodeIfPresent([String].self, forKey: .learned) ?? [],
            neverLearn: try container.decodeIfPresent([NeverLearnPair].self, forKey: .neverLearn)
                ?? [])
    }

    /// The replacements the person typed, which learning never overwrites.
    public var typedReplacements: [Replacement] {
        let learned = Set(learned)
        return replacements.filter { !learned.contains($0.spoken) }
    }

    /// The replacements learned from fixes.
    public var learnedReplacements: [Replacement] {
        let learned = Set(learned)
        return replacements.filter { learned.contains($0.spoken) }
    }
}
