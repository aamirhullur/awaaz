import AwaazCore

/// One change the person made to pasted words, and what learning makes of it.
public struct FixCandidate: Sendable, Equatable {
    /// The pasted words the person changed; the whole region when the fix as a whole was
    /// turned down.
    public let pasted: String
    /// What they changed them to.
    public let typed: String
    public let decision: FixDecision
    /// Where the pasted words sit in the take's shaped text; nil for the whole region.
    public let range: Range<Int>?
    /// The words as heard, without a possessive, when every pasted word went in as heard; the
    /// rule a person makes from an everyday word starts from them.
    public let heard: String?

    /// Creates a candidate.
    public init(
        pasted: String, typed: String, decision: FixDecision, range: Range<Int>? = nil,
        heard: String? = nil
    ) {
        self.pasted = pasted
        self.typed = typed
        self.decision = decision
        self.range = range
        self.heard = heard
    }
}

/// What learning makes of one change, with a reason for every outcome.
public enum FixDecision: Sendable, Equatable {
    /// Save the rule: `heard`, as `Replacement.key` gives it, written as `written`.
    case learn(heard: String, written: String, kind: FixLearnKind)
    /// Not yet: keep the fix as evidence for a later one.
    case pending(heard: String, written: String, reason: FixPendingReason)
    /// The changed words came from a rule or the dictionary matcher: the person corrected what
    /// the dictionary wrote, which counts against that rule and never teaches the inverse.
    case misfire(FixMisfire, typed: String)
    /// Nothing to learn.
    case reject(FixRejection)

    /// A short stable name for the outcome, for the Dev log.
    public var code: String {
        switch self {
        case .learn(_, _, let kind): "learn.\(kind.rawValue)"
        case .pending(_, _, let reason): "pending.\(reason.rawValue)"
        case .misfire(.replacement, _): "misfire.replacement"
        case .misfire(.matcher, _): "misfire.matcher"
        case .reject(let rejection): "reject.\(rejection.code)"
        }
    }
}

/// Why a rule is learned now.
public enum FixLearnKind: String, Sendable, Equatable {
    /// One fix of an uncommon heard word, its written side not a typo.
    case oneFix = "one-fix"
    /// Fixes in two or more takes, and the heard words seldom left as they were.
    case secondFix = "second-fix"
    /// Fixes of common heard words, or of words run together or split, with a heard word beside
    /// them, in three or more takes, and the words almost never left as they were.
    case repeatedFix = "repeated-fix"
}

/// Why a fix is kept for later.
public enum FixPendingReason: String, Sendable, Equatable {
    /// The first fix of words one fix is not enough for.
    case needsSecondFix = "needs-second-fix"
    /// A fix of common heard words, or of words run together or split, kept with a heard word
    /// beside them, before it is made in three takes.
    case needsRepeatedFix = "needs-repeated-fix"
    /// Another spelling was fixed in for the same heard words, or a learned rule writes another:
    /// this spelling needs fixes of its own in two takes.
    case conflictingSpelling = "conflicting-spelling"
    /// Fixed in more than one take, but left as heard in too many others.
    case fixRatio = "fix-ratio"
}

/// The rule whose output the person corrected.
public enum FixMisfire: Sendable, Equatable {
    case replacement(Replacement)
    /// A dictionary word the matcher wrote, as the person wrote it in their dictionary.
    case matcher(term: String)
}

/// Why a change teaches nothing.
public enum FixRejection: Sendable, Equatable {
    // The fix as a whole.
    /// The take was not in English.
    case notEnglish
    /// The take's text came from the live recognizer's fallback engine.
    case fallbackEngine
    /// The take was rewritten by a writing mode or a rewrite.
    case writingMode
    /// The region reads as it was pasted.
    case unchanged
    /// The region's words before the edit are not the words the take pasted.
    case provenanceMismatch
    /// More separate changes than a fix makes.
    case tooManyChanges(Int)
    /// More of the region changed than a fix changes, in percent of its words.
    case tooMuchChanged(percent: Int)

    // One change.
    /// Words added or removed, not swapped.
    case notASubstitution
    /// More words on a side than a mishearing spans.
    case tooManyWords
    /// Only punctuation, spacing, a contraction, hyphenation, a possessive or a plural changed.
    case formattingOnly
    /// The words came from a snippet.
    case snippet
    /// The words ran across text a pass removed, so they were not heard together.
    case notHeardTogether
    /// Only the case of what a rule or the matcher wrote changed, as at a sentence start:
    /// neither a mishearing nor a misfire.
    case ruleCaseOnly
    /// A side has letters outside the Latin script.
    case otherScript
    /// The heard side is common English, or a side has a digit, so no rule; the written side may
    /// be added as a dictionary word instead, which the matcher only recases or rejoins. Common
    /// heard words add one only when they sound like it; the pill says so, with Undo.
    case addWrittenAsWord(String, because: FixAddWordCause)
    /// The heard side is common English, the written side is not worth a dictionary word, and
    /// no unchanged heard word beside it could make a phrase to learn from repeated fixes.
    case commonHeard
    /// A side has a digit and the written side is not worth a dictionary word.
    case digits
    /// Only the case of common words changed.
    case caseOnlyCommon
    /// The written side is several words, one an everyday word that was not heard: words run
    /// together or split, not a spelling, and no unchanged heard word beside it could make a
    /// phrase to learn from repeated fixes.
    case everydayWritten
    /// The sides do not sound alike.
    case soundsDifferent
    /// A side has no sound to compare, such as letters outside English.
    case noSound
    /// The written side looks like a typo, not a spelling.
    case typo
    /// The person removed or twice undid this pair.
    case neverLearn
    /// The person typed a rule for the heard words.
    case typedRule(Replacement)
    /// The same rule is already learned.
    case alreadyLearned
    /// The written side is the heard side of a rule, which would chain rules.
    case writtenIsHeardSide
    /// The heard side is a snippet trigger.
    case snippetTrigger
    /// The rule would change this many past takes.
    case blastRadius(Int)

    /// A short stable name for the reason, for the Dev log.
    public var code: String {
        switch self {
        case .notEnglish: "not-english"
        case .fallbackEngine: "fallback-engine"
        case .writingMode: "writing-mode"
        case .unchanged: "unchanged"
        case .provenanceMismatch: "provenance-mismatch"
        case .tooManyChanges: "too-many-changes"
        case .tooMuchChanged: "too-much-changed"
        case .notASubstitution: "not-a-substitution"
        case .tooManyWords: "too-many-words"
        case .formattingOnly: "formatting-only"
        case .snippet: "snippet"
        case .notHeardTogether: "not-heard-together"
        case .ruleCaseOnly: "rule-case-only"
        case .otherScript: "other-script"
        case .addWrittenAsWord(_, let cause): "add-written-as-word.\(cause.rawValue)"
        case .commonHeard: "common-heard"
        case .digits: "digits"
        case .caseOnlyCommon: "case-only-common"
        case .everydayWritten: "everyday-written"
        case .soundsDifferent: "sounds-different"
        case .noSound: "no-sound"
        case .typo: "typo"
        case .neverLearn: "never-learn"
        case .typedRule: "typed-rule"
        case .alreadyLearned: "already-learned"
        case .writtenIsHeardSide: "written-is-heard-side"
        case .snippetTrigger: "snippet-trigger"
        case .blastRadius: "blast-radius"
        }
    }
}

/// Why a written side is offered as a dictionary word instead of a rule.
public enum FixAddWordCause: String, Sendable, Equatable {
    case commonHeard = "common-heard"
    case digits
}
