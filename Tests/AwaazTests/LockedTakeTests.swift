import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

/// A press during a locked take always stops it, even when the tap lost the lock and reports the
/// press as a new take: once an Escape's stale unlock ended the next take's lock in the tap, and
/// that take recorded on with every press ignored.
@Suite struct LockedTakeTests {
    func withRig(
        _ body: (TakeCoordinator, FakeRecognizer, TakeStore) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-locked-take-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let pastes = PasteLog()
        let recognizer = FakeRecognizer(takes: ["hello there", "and again"])
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        let profiles = ProfilesModel()
        let coordinator = TakeCoordinator(
            preview: PreviewModel(), history: HistoryModel(profiles: profiles),
            vocabulary: VocabularyModel(), profiles: profiles,
            settings: Settings(
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false),
            parts: parts)
        coordinator.store = store
        try await body(coordinator, recognizer, store)
        #expect(await eventually { !coordinator.hasTakeInFlight })
    }

    @Test(arguments: [HotkeyEvent.lock, .down])
    func aPressTheTapReadsAsANewTakeStopsTheLockedOne(_ press: HotkeyEvent) async throws {
        try await withRig { coordinator, recognizer, store in
            coordinator.hotkeyEvent(.lock)
            #expect(await eventually { recognizer.fed >= 10 })
            coordinator.hotkeyEvent(press)
            #expect(await eventually { (try? store.takes(limit: 10).count) == 1 })
        }
    }
}
