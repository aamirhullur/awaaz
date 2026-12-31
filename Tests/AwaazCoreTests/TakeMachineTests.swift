import Foundation
import Testing

@testable import AwaazCore

@Suite struct TakeMachineTests {
    enum Stage: CaseIterable {
        case idle
        case armed
        case recording
        case finalizing
        case shaping
        case inserting
        case storing
        case failed
    }

    private let vocabulary = ["cvix", "Awaaz"]
    private let context = TakeContext(
        appBundleID: "com.apple.Notes",
        appName: "Notes",
        windowTitle: "Plan",
        startedAt: Date(timeIntervalSince1970: 1_000)
    )
    private let receipt = Receipt(
        appName: "Notes",
        bundleID: "com.apple.Notes",
        text: "Hello there.",
        insertedAt: Date(timeIntervalSince1970: 1_001),
        anchorCaret: 12
    )

    // ADR 0013 D108
    private func machine(at stage: Stage, mode: TakeMode = .dictate) -> TakeMachine {
        var machine = TakeMachine(vocabulary: vocabulary)
        let path: [TakeEvent] = [
            .hotkeyDown(context, mode),
            .transcript(committed: "hello", volatile: "there"),
            .hotkeyUp,
            .transcriptFinished("hello there"),
            .shaped("Hello there."),
            .inserted(receipt),
        ]
        let events: [TakeEvent] =
            switch stage {
            case .idle: []
            case .failed: [.failed(.noEditableTarget)]
            case .armed: Array(path.prefix(1))
            case .recording: Array(path.prefix(2))
            case .finalizing: Array(path.prefix(3))
            case .shaping: Array(path.prefix(4))
            case .inserting: Array(path.prefix(5))
            case .storing: Array(path.prefix(6))
            }
        for event in events {
            _ = machine.handle(event)
        }
        return machine
    }

    @Test("hotkey down from idle arms and starts capture and recognition")
    func hotkeyDownArms() {
        var machine = TakeMachine(vocabulary: vocabulary)
        let effects = machine.handle(.hotkeyDown(context, .dictate))
        #expect(
            effects == [.showPreview, .startCapture, .startRecognition(vocabulary: vocabulary)])
        #expect(machine.phase == .armed(context, .dictate))
    }

    @Test("hotkey down from failed behaves like from idle")
    func hotkeyDownFromFailedArms() {
        var machine = machine(at: .failed)
        let effects = machine.handle(.hotkeyDown(context, .raw))
        #expect(
            effects == [.showPreview, .startCapture, .startRecognition(vocabulary: vocabulary)])
        #expect(machine.phase == .armed(context, .raw))
    }

    @Test("the first transcript moves armed to recording")
    func transcriptStartsRecording() {
        var machine = machine(at: .armed)
        let effects = machine.handle(.transcript(committed: "hello", volatile: "the"))
        #expect(effects.isEmpty)
        #expect(machine.phase == .recording(context, .dictate, committed: "hello", volatile: "the"))
    }

    @Test("later transcripts update the recording text")
    func transcriptUpdatesRecording() {
        var machine = machine(at: .recording)
        let effects = machine.handle(.transcript(committed: "hello there", volatile: "friend"))
        #expect(effects.isEmpty)
        #expect(
            machine.phase
                == .recording(context, .dictate, committed: "hello there", volatile: "friend"))
    }

    @Test("hotkey up finalizes", arguments: [Stage.armed, .recording])
    func hotkeyUpFinalizes(stage: Stage) {
        var machine = machine(at: stage)
        let effects = machine.handle(.hotkeyUp)
        #expect(effects == [.stopCapture, .finishRecognition])
        let committed = stage == .recording ? "hello" : ""
        #expect(machine.phase == .finalizing(context, .dictate, committed: committed))
    }

    // ADR 0006 D46
    @Test(
        "a press read once the panel gave way replaces the context and mode until the take shapes",
        arguments: [Stage.armed, .recording, .finalizing])
    func aLaterPressReadReplacesTheContext(stage: Stage) {
        var machine = machine(at: stage)
        let read = TakeContext(
            appBundleID: "com.example.Editor", appName: "Editor", selection: "old text",
            startedAt: Date(timeIntervalSince1970: 1_000))
        let mode = TakeMode.rewrite(selection: "old text")
        #expect(machine.handle(.contextRead(read, mode)).isEmpty)
        switch stage {
        case .armed:
            #expect(machine.phase == .armed(read, mode))
        case .recording:
            #expect(machine.phase == .recording(read, mode, committed: "hello", volatile: "there"))
        default:
            #expect(machine.phase == .finalizing(read, mode, committed: "hello"))
        }
    }

    // ADR 0006 D46
    @Test(
        "a press read that comes once the take is shaping or over changes nothing",
        arguments: [Stage.idle, .shaping, .inserting, .storing, .failed])
    func aLatePressReadChangesNothing(stage: Stage) {
        var machine = machine(at: stage)
        let before = machine
        #expect(machine.handle(.contextRead(context, .raw)).isEmpty)
        #expect(machine == before)
    }

    @Test(
        "a finished transcript shapes in every mode, raw included, with the mode",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func finishedTranscriptShapes(mode: TakeMode) {
        var machine = machine(at: .finalizing, mode: mode)
        let effects = machine.handle(.transcriptFinished("hello there"))
        #expect(effects == [.shape("hello there", mode)])
        #expect(machine.phase == .shaping(context, mode, transcript: "hello there"))
    }

    @Test(
        "shaped text that is empty, everything scratched, ends the take like nothing heard",
        arguments: [TakeMode.dictate, .raw, .rewrite(selection: "old text")])
    func emptyShapedTextIdles(mode: TakeMode) {
        var machine = machine(at: .shaping, mode: mode)
        let effects = machine.handle(.shaped(" \n"))
        #expect(effects == [.hidePreview])
        #expect(machine.phase == .idle)
        #expect(machine == TakeMachine(vocabulary: vocabulary))
    }

    @Test("an empty final transcript goes straight back to idle", arguments: ["", "  ", "\n\t "])
    func emptyTranscriptIdles(text: String) {
        var machine = machine(at: .finalizing)
        let effects = machine.handle(.transcriptFinished(text))
        #expect(effects == [.hidePreview])
        #expect(machine.phase == .idle)
    }

    @Test(
        "shaped text inserts outside raw mode too",
        arguments: [TakeMode.dictate, .rewrite(selection: "old text")])
    func shapedTextInserts(mode: TakeMode) {
        var machine = machine(at: .shaping, mode: mode)
        let effects = machine.handle(.shaped("Hello there."))
        #expect(effects == [.insert("Hello there.", context)])
        #expect(machine.phase == .inserting(context, mode, text: "Hello there."))
    }

    // ADR 0008 D154
    @Test("a list laid out for its field is the text stored")
    func aLaidOutListIsStored() {
        var machine = machine(at: .inserting)
        let effects = machine.handle(.laidOut("1. Milk\n2. Eggs"))
        #expect(effects.isEmpty)
        #expect(machine.phase == .inserting(context, .dictate, text: "1. Milk\n2. Eggs"))
        let stored = machine.handle(.inserted(receipt))
        #expect(
            stored == [.store(text: "1. Milk\n2. Eggs", raw: "hello there", context, receipt)])
    }

    @Test("a raw take stores the shaped text, the transcript as heard as raw, no receipt needed")
    func rawTakeStoresTranscript() {
        var machine = TakeMachine(vocabulary: vocabulary)
        _ = machine.handle(.hotkeyDown(context, .raw))
        _ = machine.handle(.hotkeyUp)
        _ = machine.handle(.transcriptFinished("um hello new line there"))
        _ = machine.handle(.shaped("um hello\nthere"))
        let effects = machine.handle(.inserted(nil))
        #expect(
            effects == [
                .store(text: "um hello\nthere", raw: "um hello new line there", context, nil)
            ])
        #expect(machine.phase == .storing(context, .raw, text: "um hello\nthere", receipt: nil))
    }

    @Test("a raw take runs from idle to idle through the shaper and never the writer")
    func rawTakeRoundTrip() {
        var machine = TakeMachine(vocabulary: vocabulary)
        let events: [TakeEvent] = [
            .hotkeyDown(context, .raw),
            .transcript(committed: "um ping", volatile: ""),
            .hotkeyUp,
            .transcriptFinished("um ping. Scratch that. Pong"),
            .shaped("Pong"),
            .inserted(receipt),
            .stored,
        ]
        let effects = events.flatMap { machine.handle($0) }
        #expect(
            effects == [
                .showPreview, .startCapture, .startRecognition(vocabulary: vocabulary),
                .stopCapture, .finishRecognition,
                .shape("um ping. Scratch that. Pong", .raw),
                .insert("Pong", context),
                .store(text: "Pong", raw: "um ping. Scratch that. Pong", context, receipt),
                .hidePreview,
            ])
        #expect(machine.phase == .idle)
    }

    @Test("stored returns to idle and hides the preview")
    func storedIdles() {
        var machine = machine(at: .storing)
        let effects = machine.handle(.stored)
        #expect(effects == [.hidePreview])
        #expect(machine.phase == .idle)
        #expect(machine == TakeMachine(vocabulary: vocabulary))
    }

    @Test(
        "escape before any word or after a failure drops the take",
        arguments: [Stage.armed, .failed])
    func escapeWithNothingHeardDrops(stage: Stage) {
        var machine = machine(at: stage)
        let effects = machine.handle(.escape)
        #expect(effects == [.cancelAll, .hidePreview])
        #expect(machine == TakeMachine(vocabulary: vocabulary))
    }

    @Test func escapeOverBlankWordsDropsTheTake() {
        var machine = machine(at: .armed)
        _ = machine.handle(.transcript(committed: " ", volatile: "\n"))
        #expect(machine.handle(.escape) == [.cancelAll, .hidePreview])
        #expect(machine.phase == .idle)
    }

    // ADR 0001 D83
    @Test func escapeWhileSpeakingHearsTheTakeOutAndStoresItUnpasted() {
        var machine = machine(at: .recording)
        #expect(machine.handle(.escape) == [.stopCapture, .finishRecognition])
        #expect(machine.isCancelled)
        #expect(
            machine.handle(.transcriptFinished("hello there"))
                == [.shape("hello there", .dictate)])
        #expect(
            machine.handle(.shaped("Hello there."))
                == [.store(text: "Hello there.", raw: "hello there", context, nil)])
        #expect(machine.isCancelled)
        #expect(machine.handle(.stored) == [.hidePreview])
        #expect(machine == TakeMachine(vocabulary: vocabulary))
    }

    // ADR 0001 D83
    @Test(arguments: [Stage.finalizing, .shaping, .inserting])
    func escapeAfterTheReleaseKeepsTheTakeGoingUnpasted(stage: Stage) {
        var machine = machine(at: stage)
        let phase = machine.phase
        #expect(machine.handle(.escape).isEmpty)
        #expect(machine.isCancelled)
        #expect(machine.phase == phase)
    }

    // ADR 0001 D83
    @Test func escapeOnceTheTakeLandedChangesNothing() {
        var machine = machine(at: .storing)
        let before = machine
        #expect(machine.handle(.escape).isEmpty)
        #expect(machine == before)
    }

    @Test(
        "discard drops the take from every phase except idle",
        arguments: Stage.allCases.filter { $0 != .idle })
    func discardDrops(stage: Stage) {
        var machine = machine(at: stage)
        let effects = machine.handle(.discard)
        #expect(effects == [.cancelAll, .hidePreview])
        #expect(machine.phase == .idle)
        #expect(machine == TakeMachine(vocabulary: vocabulary))
    }

    @Test(
        "escape, discard and hotkey up while idle are ignored",
        arguments: [TakeEvent.escape, .discard, .hotkeyUp])
    func idleIgnoresReleaseAndEscape(event: TakeEvent) {
        var machine = TakeMachine(vocabulary: vocabulary)
        #expect(machine.handle(event).isEmpty)
        #expect(machine.phase == .idle)
    }

    @Test("a failure moves any phase to failed", arguments: Stage.allCases)
    func failureFailsFromAnywhere(stage: Stage) {
        var machine = machine(at: stage)
        let effects = machine.handle(.failed(.captureFailed("no input device")))
        #expect(effects == [.cancelAll])
        #expect(machine.phase == .failed(.captureFailed("no input device")))
    }

    // ADR 0001 D81
    @Test(
        "a capture that ended by itself with audio ends the take as its release does",
        arguments: [Stage.armed, .recording])
    func aCaptureThatEndedWithAudioIsARelease(stage: Stage) {
        var ended = machine(at: stage)
        var released = machine(at: stage)
        #expect(
            ended.handle(.captureEnded("gone", heard: true)) == [.stopCapture, .finishRecognition])
        _ = released.handle(.hotkeyUp)
        #expect(ended == released)
    }

    // ADR 0001 D81
    @Test(
        "a capture that ended by itself with nothing heard fails the take",
        arguments: [Stage.armed, .recording, .finalizing])
    func aCaptureThatHeardNothingFails(stage: Stage) {
        var machine = machine(at: stage)
        #expect(machine.handle(.captureEnded("gone", heard: false)) == [.cancelAll])
        #expect(machine.phase == .failed(.captureFailed("gone")))
    }

    @Test(
        "events that do not apply to a phase are ignored",
        arguments: [
            (Stage.idle, TakeEvent.transcript(committed: "x", volatile: "")),
            (.idle, .transcriptFinished("x")),
            (.idle, .shaped("x")),
            (.idle, .inserted(nil)),
            (.idle, .stored),
            (.armed, .hotkeyDown(TakeContext(startedAt: Date(timeIntervalSince1970: 0)), .raw)),
            (.armed, .transcriptFinished("x")),
            (.armed, .shaped("x")),
            (.armed, .stored),
            (.recording, .inserted(nil)),
            (.finalizing, .transcript(committed: "x", volatile: "")),
            (.finalizing, .hotkeyUp),
            (.finalizing, .captureEnded("gone", heard: true)),
            (.finalizing, .shaped("x")),
            (.shaping, .transcriptFinished("x")),
            (.shaping, .laidOut("x")),
            (.inserting, .stored),
            (.storing, .inserted(nil)),
            (.storing, .laidOut("x")),
            (.storing, .hotkeyUp),
            (.storing, .captureEnded("gone", heard: true)),
            (.idle, .captureEnded("gone", heard: false)),
            (.failed, .captureEnded("gone", heard: false)),
            (.failed, .hotkeyUp),
            (.failed, .stored),
            (.failed, .transcript(committed: "x", volatile: "")),
        ])
    func inapplicableEventsAreIgnored(stage: Stage, event: TakeEvent) {
        var machine = machine(at: stage)
        let before = machine
        #expect(machine.handle(event).isEmpty)
        #expect(machine == before)
    }

    @Test(
        "preview text follows the phase",
        arguments: [
            (Stage.idle, "", ""),
            (.armed, "", ""),
            (.recording, "hello", "there"),
            (.finalizing, "hello", ""),
            (.shaping, "hello there", ""),
            (.inserting, "Hello there.", ""),
            (.storing, "Hello there.", ""),
            (.failed, "", ""),
        ])
    func previewTextFollowsPhase(stage: Stage, committed: String, volatile: String) {
        let machine = machine(at: stage)
        #expect(machine.previewText == (committed, volatile))
    }

    @Test("a dictate take runs from idle to idle with the effects in order")
    func dictateTakeRoundTrip() {
        var machine = TakeMachine(vocabulary: vocabulary)
        let events: [TakeEvent] = [
            .hotkeyDown(context, .dictate),
            .transcript(committed: "", volatile: "ping"),
            .transcript(committed: "ping zovek", volatile: ""),
            .hotkeyUp,
            .transcriptFinished("ping zovek"),
            .shaped("Ping Zovek."),
            .inserted(receipt),
            .stored,
        ]
        let effects = events.flatMap { machine.handle($0) }
        #expect(
            effects == [
                .showPreview, .startCapture, .startRecognition(vocabulary: vocabulary),
                .stopCapture, .finishRecognition,
                .shape("ping zovek", .dictate),
                .insert("Ping Zovek.", context),
                .store(text: "Ping Zovek.", raw: "ping zovek", context, receipt),
                .hidePreview,
            ])
        #expect(machine.phase == .idle)
    }
}
