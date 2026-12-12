import AwaazCore
import Foundation
import Testing

@testable import AwaazWriting

@Suite struct PromptBuilderTests {
    private let builder = PromptBuilder()
    private let vocabulary = ["cvix", "Awaaz", "Tidefield", "kelvin", "Zovek"]

    private let base = PromptBuilder.bakeoffSystemPrompt

    private static func profile(
        _ tone: AppProfile.Tone, lists: Bool, level: AppProfile.RewriteLevel
    ) -> AppProfile {
        AppProfile(
            id: "test", name: "Test", bundleIDs: [], tone: tone, allowsLists: lists,
            rewriteLevel: level)
    }

    private let baseNoLists =
        "You clean up dictated speech. Rules: keep the speaker's meaning, wording, tone and "
        + "formality; do not paraphrase or summarize. Remove filler words (um, uh, you know, "
        + "like), stutters, accidental repetition and abandoned false starts. For "
        + "self-corrections such as 'X, sorry, Y' or 'X, actually Y', keep only Y. Add "
        + "punctuation, capitalization and paragraphs. Write clear numbers as digits. Never make "
        + "lists: keep everything as prose even when the speaker enumerates items. Use the "
        + "spelling in the vocabulary list when a word sounds like one of them. Return only the "
        + "cleaned text, nothing else."

    @Test("the base prompt contains the list sentence the profiles replace")
    func baseContainsListsRule() {
        #expect(PromptBuilder.bakeoffSystemPrompt.contains(PromptBuilder.listsRule))
    }

    @Test("dictation in the terminal: no lists, plain tone, light edits")
    func terminalDictation() {
        let request = WriteRequest(
            shaped: "ping Zovek about the cvix pane",
            profile: .terminal,
            context: TakeContext(appBundleID: "com.apple.Terminal", appName: "Terminal"),
            vocabulary: vocabulary)
        let prompt = builder.prompt(for: request)
        #expect(
            prompt.system == baseNoLists + "\n"
                + "Where the wording leaves room, keep it plain and direct, as typed into a "
                + "terminal.\n"
                + "Keep edits light: remove fillers and fix punctuation, but leave sentence "
                + "structure alone.")
        #expect(
            prompt.user == "Vocabulary: cvix, Awaaz, Tidefield, kelvin, Zovek\n\n"
                + "Context:\nApp: Terminal\n\n"
                + "Dictation:\nping Zovek about the cvix pane")
    }

    @Test("dictation in docs: lists allowed, window, field text and clipboard in the context")
    func docsDictation() {
        let request = WriteRequest(
            shaped: "first review the copy, second send the timeline",
            profile: Self.profile(.neutral, lists: true, level: .full),
            context: TakeContext(
                appBundleID: "com.apple.Notes",
                appName: "Notes",
                windowTitle: "Launch plan",
                fieldText: "Plan for tomorrow:\n",
                clipboard: "https://example.com/timeline"),
            vocabulary: ["Yenza"])
        let prompt = builder.prompt(for: request)
        #expect(
            prompt.system == base + "\n"
                + "Where the wording leaves room, keep the tone neutral.\n"
                + "Edit freely for readability: split run-on sentences and break paragraphs, "
                + "without changing the speaker's word choices.")
        #expect(
            prompt.user == "Vocabulary: Yenza\n\n"
                + "Context:\nApp: Notes\nWindow: Launch plan\n"
                + "Field text:\nPlan for tomorrow:\n"
                + "Clipboard:\nhttps://example.com/timeline\n\n"
                + "Dictation:\nfirst review the copy, second send the timeline")
    }

    @Test("a selection replaces the field text in the context")
    func selectionBeatsFieldText() {
        let request = WriteRequest(
            shaped: "hello",
            profile: .default,
            context: TakeContext(selection: "chosen words", fieldText: "the whole field"))
        let prompt = builder.prompt(for: request)
        #expect(prompt.user == "Context:\nSelection:\nchosen words\n\nDictation:\nhello")
    }

    @Test("rewrite mode swaps the task and puts the selection and instruction in the user prompt")
    func chatRewrite() {
        let request = WriteRequest(
            shaped: "make this shorter and more confident",
            mode: .rewrite(selection: "I think we could maybe try to ship on Thursday?"),
            profile: Self.profile(.casual, lists: false, level: .standard),
            context: TakeContext(
                appBundleID: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                windowTitle: "#launch",
                selection: "I think we could maybe try to ship on Thursday?",
                fieldText: "ignored in rewrite mode"),
            vocabulary: vocabulary)
        let prompt = builder.prompt(for: request)
        #expect(
            prompt.system == PromptBuilder.rewriteTask + "\n"
                + PromptBuilder.noListsRule + "\n"
                + "Where the wording leaves room, keep it casual and conversational, as in a "
                + "chat message.")
        #expect(
            prompt.user == "Vocabulary: cvix, Awaaz, Tidefield, kelvin, Zovek\n\n"
                + "Context:\nApp: Slack\nWindow: #launch\n\n"
                + "Selection:\nI think we could maybe try to ship on Thursday?\n\n"
                + "Instruction:\nmake this shorter and more confident")
    }

    @Test("a continuation adds the previous take and the instruction to continue it")
    func continuation() {
        let request = WriteRequest(
            shaped: "and then confirm the date with the team",
            context: TakeContext(),
            previousTake: "First, review the homepage copy.")
        let prompt = builder.prompt(for: request)
        #expect(
            prompt.system == base + "\n"
                + "Where the wording leaves room, keep the tone neutral.\n"
                + PromptBuilder.continuationRule)
        #expect(
            prompt.user == "Previous take:\nFirst, review the homepage copy.\n\n"
                + "Dictation:\nand then confirm the date with the team")
    }

    @Test("a profile's own prompt text is appended and blank fields are skipped")
    func customPromptAndBlanks() {
        var profile = Self.profile(.professional, lists: true, level: .full)
        profile.prompt = "  Sign emails with just the first name.  "
        let request = WriteRequest(
            shaped: "thanks",
            profile: profile,
            context: TakeContext(appName: "  ", windowTitle: "", selection: "\n", clipboard: ""),
            previousTake: "   ")
        let prompt = builder.prompt(for: request)
        #expect(
            prompt.system == base + "\n"
                + "Where the wording leaves room, keep it polished and professional, as in an "
                + "email.\n"
                + "Edit freely for readability: split run-on sentences and break paragraphs, "
                + "without changing the speaker's word choices.\n"
                + "Sign emails with just the first name.")
        #expect(prompt.user == "Dictation:\nthanks")
    }

    @Test("selection and clipboard are cut to the context limit")
    func truncation() {
        let long = String(repeating: "abcdefghij", count: 200)
        let request = WriteRequest(
            shaped: "reply",
            context: TakeContext(selection: long, clipboard: long))
        let user = builder.prompt(for: request).user
        let cut = String(long.prefix(PromptBuilder.contextLimit)) + "..."
        #expect(user == "Context:\nSelection:\n\(cut)\nClipboard:\n\(cut)\n\nDictation:\nreply")
        #expect(!user.contains(long))
    }
}
