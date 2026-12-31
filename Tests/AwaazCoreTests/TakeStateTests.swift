import Foundation
import Testing

@testable import AwaazCore

@Suite struct TakeStateTests {
    enum Change: CaseIterable {
        case read
        case hear
        case release
        case transcribed
        case shaped
        case laidOut
        case inserted

        func apply(to state: inout TakeState) {
            switch self {
            case .read: state.read(TakeContext(startedAt: Date(timeIntervalSince1970: 0)), .raw)
            case .hear: state.hear(committed: "x", volatile: "")
            case .release: _ = state.release()
            case .transcribed: _ = state.transcribed("x")
            case .shaped: _ = state.shaped("x")
            case .laidOut: state.laidOut("x")
            case .inserted: state.inserted()
            }
        }
    }

    private let context = TakeContext(
        appBundleID: "com.apple.Notes",
        appName: "Notes",
        windowTitle: "Plan",
        startedAt: Date(timeIntervalSince1970: 1_000)
    )

    // ADR 0013 D108
    private func state(at stage: TakeState.Stage, mode: TakeMode = .dictate) -> TakeState {
        var state = TakeState(context, mode)
        if stage == .armed { return state }
        state.hear(committed: "hello", volatile: "there")
        if stage == .recording { return state }
        let released = state.release()
        #expect(released)
        if stage == .finalizing { return state }
        let heard = state.transcribed("hello there")
        #expect(heard)
        if stage == .shaping { return state }
        let shaped = state.shaped("Hello there.")
        #expect(shaped)
        if stage == .inserting { return state }
        state.inserted()
        return state
    }

    @Test("a press arms with its context and mode and no words")
    func aPressArms() {
        let state = TakeState(context, .raw)
        #expect(state.stage == .armed)
        #expect(state.context == context)
        #expect(state.mode == .raw)
        #expect(!state.isCancelled)
    }

    @Test("the first transcript moves armed to recording")
    func transcriptStartsRecording() {
        var state = state(at: .armed)
        state.hear(committed: "hello", volatile: "the")
        #expect(state.stage == .recording)
        #expect([state.text, state.volatile] == ["hello", "the"])
        #expect(state.context == context)
    }

    @Test("later transcripts update the recording text")
    func transcriptUpdatesRecording() {
        var state = state(at: .recording)
        state.hear(committed: "hello there", volatile: "friend")
        #expect(state.stage == .recording)
        #expect([state.text, state.volatile] == ["hello there", "friend"])
    }

    @Test("hotkey up finalizes", arguments: [TakeState.Stage.armed, .recording])
    func hotkeyUpFinalizes(stage: TakeState.Stage) {
        var state = state(at: stage)
        #expect(stage.records)
        let released = state.release()
        #expect(released)
        #expect(state.stage == .finalizing)
        #expect(!state.stage.records)
        #expect(state.text == (stage == .recording ? "hello" : ""))
        #expect(state.volatile.isEmpty)
        #expect(!state.isCancelled)
    }

    // ADR 0006 D46
    @Test(
        "a press read once the panel gave way replaces the context and mode until the take shapes",
        arguments: [TakeState.Stage.armed, .recording, .finalizing])
    func aLaterPressReadReplacesTheContext(stage: TakeState.Stage) {
        let before = state(at: stage)
        var state = before
        let read = TakeContext(
            appBundleID: "com.example.Editor", appName: "Editor", selection: "old text",
            startedAt: Date(timeIntervalSince1970: 1_000))
        let mode = TakeMode.rewrite(selection: "old text")
        state.read(read, mode)
        #expect(state.context == read)
        #expect(state.mode == mode)
        #expect(state.stage == stage)
        #expect([state.text, state.volatile] == [before.text, before.volatile])
    }

    @Test(
        "a finished transcript shapes in every mode, raw included, with the mode",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func finishedTranscriptShapes(mode: TakeMode) {
        var state = state(at: .finalizing, mode: mode)
        let heard = state.transcribed("hello there")
        #expect(heard)
        #expect(state.stage == .shaping)
        #expect(state.mode == mode)
        #expect(state.context == context)
        #expect(state.raw == "hello there")
        #expect(state.text == "hello there")
    }

    @Test(
        "shaped text that is empty, everything scratched, ends the take like nothing heard",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func emptyShapedTextLeavesNothing(mode: TakeMode) {
        var state = state(at: .shaping, mode: mode)
        let before = state
        let shaped = state.shaped(" \n")
        #expect(!shaped)
        #expect(state == before)
    }

    @Test("an empty final transcript ends the take", arguments: ["", "  ", "\n\t "])
    func emptyTranscriptLeavesNothing(text: String) {
        var state = state(at: .finalizing)
        let before = state
        let heard = state.transcribed(text)
        #expect(!heard)
        #expect(state == before)
    }

    @Test(
        "shaped text inserts in every mode",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func shapedTextInserts(mode: TakeMode) {
        var state = state(at: .shaping, mode: mode)
        let shaped = state.shaped("Hello there.")
        #expect(shaped)
        #expect(state.stage == .inserting)
        #expect(state.mode == mode)
        #expect(state.context == context)
        #expect(state.text == "Hello there.")
    }

    // ADR 0008 D154
    @Test("a list laid out for its field is the text stored")
    func aLaidOutListIsStored() {
        var state = state(at: .inserting)
        state.laidOut("1. Milk\n2. Eggs")
        #expect(state.stage == .inserting)
        #expect(state.text == "1. Milk\n2. Eggs")
        state.inserted()
        #expect(state.stage == .storing)
        #expect([state.text, state.raw] == ["1. Milk\n2. Eggs", "hello there"])
    }

    @Test("a raw take stores the shaped text, and the transcript as heard as raw")
    func rawTakeStoresTranscript() {
        var state = TakeState(context, .raw)
        let released = state.release()
        #expect(released)
        let heard = state.transcribed("um hello new line there")
        #expect(heard)
        let shaped = state.shaped("um hello\nthere")
        #expect(shaped)
        state.inserted()
        #expect(state.stage == .storing)
        #expect(state.mode == .raw)
        #expect(state.context == context)
        #expect([state.text, state.raw] == ["um hello\nthere", "um hello new line there"])
        #expect(!state.isCancelled)
    }

    @Test("escape before any word drops the take")
    func escapeWithNothingHeardDrops() {
        var state = state(at: .armed)
        let answer = state.escape()
        #expect(answer == .drop)
        #expect(!state.isCancelled)
    }

    @Test func escapeOverBlankWordsDropsTheTake() {
        var state = state(at: .armed)
        state.hear(committed: " ", volatile: "\n")
        let answer = state.escape()
        #expect(answer == .drop)
        #expect(!state.isCancelled)
    }

    // ADR 0001 D83
    @Test(arguments: [("hello", ""), ("", "hello")])
    func escapeWhileSpeakingHearsTheTakeOutAndStoresItUnpasted(
        committed: String, volatile: String
    ) {
        var state = state(at: .armed)
        state.hear(committed: committed, volatile: volatile)
        let answer = state.escape()
        #expect(answer == .hearOut)
        #expect(state.isCancelled)
        #expect(state.stage == .finalizing)
        let heard = state.transcribed("hello there")
        #expect(heard)
        let shaped = state.shaped("Hello there.")
        #expect(shaped)
        #expect(state.stage == .storing)
        #expect([state.text, state.raw] == ["Hello there.", "hello there"])
        #expect(state.context == context)
        #expect(state.isCancelled)
    }

    // ADR 0001 D83
    @Test(arguments: [TakeState.Stage.finalizing, .shaping, .inserting])
    func escapeAfterTheReleaseKeepsTheTakeGoingUnpasted(stage: TakeState.Stage) {
        var state = state(at: stage)
        let answer = state.escape()
        #expect(answer == .keep)
        #expect(state.isCancelled)
        #expect(state.stage == stage)
    }

    // ADR 0001 D83
    @Test func escapeOnceTheTakeLandedChangesNothing() {
        var state = state(at: .storing)
        let before = state
        let answer = state.escape()
        #expect(answer == .keep)
        #expect(state == before)
    }

    // ADR 0006 D46
    @Test(
        "changes that do not apply to a stage are ignored",
        arguments: [
            (TakeState.Stage.armed, [Change.transcribed, .shaped, .laidOut, .inserted]),
            (.recording, [.transcribed, .shaped, .laidOut, .inserted]),
            (.finalizing, [.hear, .release, .shaped, .laidOut, .inserted]),
            (.shaping, [.read, .hear, .release, .transcribed, .laidOut, .inserted]),
            (.inserting, [.read, .hear, .release, .transcribed, .shaped]),
            (.storing, Change.allCases),
        ])
    func inapplicableChangesAreIgnored(stage: TakeState.Stage, changes: [Change]) {
        let before = state(at: stage)
        for change in changes {
            var state = before
            change.apply(to: &state)
            #expect(state == before, "\(change)")
        }
    }

    @Test(
        "the text to show follows the stage",
        arguments: [
            (TakeState.Stage.armed, "", ""),
            (.recording, "hello", "there"),
            (.finalizing, "hello", ""),
            (.shaping, "hello there", ""),
            (.inserting, "Hello there.", ""),
            (.storing, "Hello there.", ""),
        ])
    func textFollowsStage(stage: TakeState.Stage, text: String, volatile: String) {
        let state = state(at: stage)
        #expect([state.text, state.volatile] == [text, volatile])
    }
}
