import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0006 D39
@Suite struct ScreenWordsTakeTests {
    private func take(
        hearing heard: String, screen: String, usesScreenWords: Bool = true
    ) async throws -> TakeRecord? {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-screen-words-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        let record: TakeRecord?
        do {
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
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            let coordinator = TakeCoordinator(
                preview: PreviewModel(), history: HistoryModel(),
                vocabulary: VocabularyModel(),
                settings: Settings(
                    mutesOtherAudio: false, locale: Locale(identifier: "en_US"), saveAudio: false,
                    learnFromFixes: false, usesScreenWords: usesScreenWords),
                parts: parts)
            coordinator.store = store
            leftovers = Leftovers(coordinator, store)
            // ADR 0013 D404
            let (stored, storing) = AsyncStream.makeStream(of: UUID.self)
            coordinator.stored = { storing.yield($0) }
            var storedTakes = stored.makeAsyncIterator()
            coordinator.hotkeyEvent(.down)
            await recognizer.waitUntilFed(10)
            coordinator.hotkeyEvent(.up)
            let first = await storedTakes.next(isolation: #isolation)
            let id = try #require(first)
            #expect(!coordinator.hasTakeInFlight)
            #expect(try store.takes(limit: 10).map(\.id) == [id])
            record = try store.take(id: id)
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
        return record
    }

    @Test func aNameOnScreenFixesTheWordHeardForIt() async throws {
        let record = try await take(
            hearing: "open cloud code now", screen: "I asked Claude to fix the bug and Claude did")
        #expect(record?.finalText.contains("Claude code") == true)
        #expect(record?.rawText.contains("cloud code") == true)
    }

    // ADR 0008 D156
    @Test func aListOfTasksOnScreenLeavesAnEverydayWordAsHeard() async throws {
        let record = try await take(
            hearing: "What time is it? I know what they asked for",
            screen: "a task named Wait for the build, then Wait for the tests")
        #expect(record?.finalText == record?.rawText)
        #expect(record?.finalText.contains("Wait") == false)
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
