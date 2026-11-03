import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

/// A take reads the names in the front window at the press and writes them over the sound-alike
/// words it heard; the stored transcript stays as heard, and off reads nothing.
@Suite struct ScreenWordsTakeTests {
    /// Takes one take that hears `heard` with `screen` in the front window, and returns it.
    private func take(
        hearing heard: String, screen: String, usesScreenWords: Bool = true
    ) async throws -> TakeRecord? {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-screen-words-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let pastes = PasteLog()
        let recognizer = FakeRecognizer(takes: [heard])
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.otherAudio = FakeOtherAudio(audible: false)
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility(screen: screen)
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
                mutesOtherAudio: false, locale: Locale(identifier: "en_US"), saveAudio: false,
                learnFromFixes: false, usesScreenWords: usesScreenWords),
            parts: parts)
        coordinator.store = store
        coordinator.hotkeyEvent(.down)
        #expect(await eventually { recognizer.fed >= 10 })
        coordinator.hotkeyEvent(.up)
        #expect(await eventually { (try? store.takes(limit: 10).count) == 1 })
        #expect(await eventually { !coordinator.hasTakeInFlight })
        return try store.takes(limit: 10).first.flatMap { try store.take(id: $0.id) }
    }

    @Test func aNameOnScreenFixesTheWordHeardForIt() async throws {
        let record = try await take(
            hearing: "open cloud code now", screen: "I asked Claude to fix the bug and Claude did")
        #expect(record?.finalText.contains("Claude code") == true)
        #expect(record?.rawText.contains("cloud code") == true)
    }

    @Test func offLeavesTheHeardWord() async throws {
        let record = try await take(
            hearing: "open cloud code now", screen: "I asked Claude to fix the bug and Claude did",
            usesScreenWords: false)
        #expect(record?.finalText.contains("cloud code") == true)
    }

    @Test func aWordAfterAnotherNameStays() async throws {
        let record = try await take(
            hearing: "move it to Google's cloud",
            screen: "I asked Claude about the cloud bill and Claude knew")
        #expect(record?.finalText.contains("Google's cloud") == true)
    }
}
