import AwaazCore
import Foundation

/// Builds the system and user prompts for one write request: the bake-off prompt extended per
/// profile, swapped for a rewrite task in rewrite mode, plus the vocabulary, context and text.
public struct PromptBuilder: Sendable, Equatable {
    /// The system prompt the writer bake-off chose.
    public static let bakeoffSystemPrompt =
        "You clean up dictated speech. Rules: keep the speaker's meaning, wording, tone and "
        + "formality; do not paraphrase or summarize. Remove filler words (um, uh, you know, "
        + "like), stutters, accidental repetition and abandoned false starts. For "
        + "self-corrections such as 'X, sorry, Y' or 'X, actually Y', keep only Y. Add "
        + "punctuation, capitalization and paragraphs. Write clear numbers as digits. Make a "
        + "numbered or bulleted list only when the speaker clearly enumerates items with markers "
        + "like 'first, second' or 'one, two'; otherwise keep prose. Use the spelling in the "
        + "vocabulary list when a word sounds like one of them. Return only the cleaned text, "
        + "nothing else."

    /// Selection, field text and clipboard are cut to this many characters.
    public static let contextLimit = 1500

    /// The list sentence inside the bake-off prompt; profiles that forbid lists replace it.
    static let listsRule =
        "Make a numbered or bulleted list only when the speaker clearly enumerates items with "
        + "markers like 'first, second' or 'one, two'; otherwise keep prose."

    static let noListsRule =
        "Never make lists: keep everything as prose even when the speaker enumerates items."

    static let rewriteTask =
        "You rewrite a selected passage according to a spoken instruction. Rules: apply the "
        + "instruction to the selection and keep everything it does not mention: meaning, facts, "
        + "names, tone and formality. Ignore filler words, stutters and false starts in the "
        + "instruction. Use the spelling in the vocabulary list when a word sounds like one of "
        + "them. Return only the rewritten passage, nothing else."

    static let continuationRule =
        "The speaker is continuing a passage they dictated a moment ago; the previous take is "
        + "given. Continue it in the same tense, tone and structure, picking up any list or "
        + "paragraph in progress. Return only the new text, not the previous take."

    /// Creates a prompt builder.
    public init() {}

    /// The system and user prompts for `request`.
    public func prompt(for request: WriteRequest) -> (system: String, user: String) {
        (system: system(for: request), user: user(for: request))
    }

    private func system(for request: WriteRequest) -> String {
        let profile = request.profile
        let listsRule = profile.allowsLists ? Self.listsRule : Self.noListsRule
        var lines: [String] = []
        if case .rewrite = request.mode {
            lines.append(Self.rewriteTask)
            lines.append(listsRule)
        } else {
            lines.append(
                Self.bakeoffSystemPrompt.replacingOccurrences(of: Self.listsRule, with: listsRule))
        }
        lines.append(Self.toneLine(for: profile.tone))
        if let level = Self.levelLine(for: profile.rewriteLevel) {
            lines.append(level)
        }
        if let prompt = Self.cleaned(profile.prompt) {
            lines.append(prompt)
        }
        if request.mode == .dictate, Self.cleaned(request.previousTake) != nil {
            lines.append(Self.continuationRule)
        }
        return lines.joined(separator: "\n")
    }

    private func user(for request: WriteRequest) -> String {
        var sections: [String] = []
        if !request.vocabulary.isEmpty {
            sections.append("Vocabulary: " + request.vocabulary.joined(separator: ", "))
        }
        let context = request.context
        var lines: [String] = []
        if let app = Self.cleaned(context.appName) { lines.append("App: \(app)") }
        if let title = Self.cleaned(context.windowTitle) { lines.append("Window: \(title)") }
        var selection: String?
        if case .rewrite(let selected) = request.mode {
            selection = selected
        } else if let text = Self.cleaned(context.selection) {
            lines.append("Selection:\n" + Self.cut(text))
        } else if let text = Self.cleaned(context.fieldText) {
            lines.append("Field text:\n" + Self.cut(text))
        }
        if let text = Self.cleaned(context.clipboard) {
            lines.append("Clipboard:\n" + Self.cut(text))
        }
        if !lines.isEmpty {
            sections.append("Context:\n" + lines.joined(separator: "\n"))
        }
        if let selection {
            sections.append("Selection:\n" + selection)
            sections.append("Instruction:\n" + request.shaped)
        } else {
            if let previous = Self.cleaned(request.previousTake) {
                sections.append("Previous take:\n" + previous)
            }
            sections.append("Dictation:\n" + request.shaped)
        }
        return sections.joined(separator: "\n\n")
    }

    private static func toneLine(for tone: AppProfile.Tone) -> String {
        switch tone {
        case .plain:
            "Where the wording leaves room, keep it plain and direct, as typed into a terminal."
        case .casual:
            "Where the wording leaves room, keep it casual and conversational, as in a chat "
                + "message."
        case .neutral:
            "Where the wording leaves room, keep the tone neutral."
        case .professional:
            "Where the wording leaves room, keep it polished and professional, as in an email."
        }
    }

    private static func levelLine(for level: AppProfile.RewriteLevel) -> String? {
        switch level {
        case .light:
            "Keep edits light: remove fillers and fix punctuation, but leave sentence structure "
                + "alone."
        case .standard:
            nil
        case .full:
            "Edit freely for readability: split run-on sentences and break paragraphs, without "
                + "changing the speaker's word choices."
        }
    }

    /// The text without surrounding whitespace, or nil when nothing is left.
    private static func cleaned(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The first `contextLimit` characters, marked when something was cut.
    private static func cut(_ text: String) -> String {
        guard text.count > contextLimit else { return text }
        return String(text.prefix(contextLimit)) + "..."
    }
}
