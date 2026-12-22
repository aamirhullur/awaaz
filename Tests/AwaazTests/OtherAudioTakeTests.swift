import AwaazAudio
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0003 D153
@Suite struct OtherAudioTakeTests {
    struct Rig {
        let coordinator: TakeCoordinator
        let capture: FakeCapture
        let recognizer: FakeRecognizer
        let otherAudio: FakeOtherAudio
        let store: TakeStore
    }

    func withRig(
        mutes: Bool = true, neverMute: [AwaazCore.Settings.MuteException] = [],
        playing: OutputRoute? = .speakers,
        recognizer: FakeRecognizer = FakeRecognizer(takes: ["hello there", "and again"]),
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-other-audio-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let pastes = PasteLog()
            let capture = FakeCapture()
            let fakeOtherAudio = FakeOtherAudio(playing: playing)
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.capture = capture
            parts.recognizer = recognizer
            parts.otherAudio = fakeOtherAudio
            parts.focus = FakeFocus()
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            let coordinator = TakeCoordinator(
                preview: PreviewModel(), history: HistoryModel(),
                vocabulary: VocabularyModel(),
                settings: Settings(
                    mutesOtherAudio: mutes, neverMute: neverMute,
                    locale: Locale(identifier: "en_US"),
                    saveAudio: false, learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            try await body(
                Rig(
                    coordinator: coordinator, capture: capture, recognizer: recognizer,
                    otherAudio: fakeOtherAudio, store: store))
            // ADR 0013 D234
            #expect(await eventually { !coordinator.hasTakeInFlight })
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    private func press(_ rig: Rig) async {
        let fed = rig.recognizer.fed
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed >= fed + 10 })
    }

    @Test func aTakeOverPlayingAudioMutesItUntilItsCaptureEnds() async throws {
        try await withRig { rig in
            await press(rig)
            #expect(rig.otherAudio.mutes == 1)
            #expect(rig.otherAudio.unmutes == 0)
            #expect(rig.capture.preRolls == [false])
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.otherAudio.unmutes == 1)
        }
    }

    @Test func theNeverMuteAppsKeepPlaying() async throws {
        let zoom = AwaazCore.Settings.MuteException(bundleID: "us.zoom.xos", name: "zoom.us")
        try await withRig(neverMute: [zoom]) { rig in
            await press(rig)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(rig.otherAudio.exceptions == [["us.zoom.xos"]])
        }
    }

    @Test func anEscapedTakeUnmutes() async throws {
        try await withRig { rig in
            await press(rig)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(rig.otherAudio.mutes == 1)
        }
    }

    @Test func aTakeThatHearsNothingUnmutesOnce() async throws {
        try await withRig(recognizer: FakeRecognizer(takes: [""])) { rig in
            await press(rig)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.isEmpty)
            #expect(rig.otherAudio.mutes == 1)
        }
    }

    @Test func aTakeRefusedWhileTheModelsPrepareUnmutesOnce() async throws {
        try await withRig(recognizer: FakeRecognizer(takes: ["hello"], refusals: 1)) { rig in
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(rig.otherAudio.mutes == 1)
        }
    }

    @Test func everyTakeMutesAndUnmutesOnce() async throws {
        try await withRig { rig in
            for count in 1...2 {
                await press(rig)
                rig.coordinator.hotkeyEvent(.up)
                #expect(await eventually { (try? rig.store.takes(limit: 10).count) == count })
            }
            #expect(rig.otherAudio.mutes == 2)
            #expect(await eventually { rig.otherAudio.unmutes == 2 })
            #expect(rig.capture.preRolls == [false, false])
        }
    }

    // ADR 0003 D223
    @Test func aVideoInHeadphonesIsMutedAndTheFirstWordIsKept() async throws {
        try await withRig(playing: .headphones) { rig in
            await press(rig)
            #expect(rig.otherAudio.mutes == 1)
            #expect(rig.capture.preRolls == [true])
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.otherAudio.unmutes == 1)
            #expect(rig.otherAudio.calls.first?.contains("us.zoom.xos") == true)
        }
    }

    // ADR 0003 D223
    @Test func theAppOfTheMeetingBeingRecordedCountsAsACall() async throws {
        try await withRig(playing: .headphones) { rig in
            rig.coordinator.meetingApp = "com.example.browser"
            await press(rig)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(rig.otherAudio.calls.first?.contains("com.example.browser") == true)
        }
    }

    @Test func nothingPlayingKeepsThePreRollAndNeedsNoUnmute() async throws {
        try await withRig(playing: nil) { rig in
            await press(rig)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.otherAudio.unmutes == 0)
            #expect(rig.capture.preRolls == [true])
        }
    }

    @Test func offNeverTouchesOtherAudio() async throws {
        try await withRig(mutes: false) { rig in
            await press(rig)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { (try? rig.store.takes(limit: 10).count) == 1 })
            #expect(rig.otherAudio.mutes == 0)
            #expect(rig.otherAudio.unmutes == 0)
            #expect(rig.otherAudio.prepared == 0)
            #expect(rig.capture.preRolls == [true])
        }
    }

    // ADR 0003 D154
    @Test func turningMutingOnAsksForTheGrantAtOnce() async throws {
        try await withRig(mutes: false) { rig in
            #expect(rig.otherAudio.prepared == 0)
            rig.coordinator.settings.mutesOtherAudio = true
            #expect(rig.otherAudio.prepared == 1)
            rig.coordinator.settings.neverMute = [.init(bundleID: "us.zoom.xos", name: "zoom.us")]
            #expect(rig.otherAudio.prepared == 1)
        }
    }
}
