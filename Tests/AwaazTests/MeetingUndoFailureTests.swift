import AwaazCore
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D365
@MainActor @Suite struct MeetingUndoFailureTests {
    private static let id = UUID()

    private func withDeletedMeeting(
        _ body: (MeetingsModel, TakeStore, UndoManager, StoredMeeting) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-meeting-undo-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let start = Date(timeIntervalSince1970: 1_791_000_000)
        try store.createMeeting(
            MeetingRecord(
                id: Self.id, startedAt: start, endedAt: start.addingTimeInterval(60),
                appName: "Parley", state: .ready, locale: "en_US"), speakers: [])
        let stored = try #require(try store.storedMeeting(id: Self.id))
        let model = MeetingsModel(center: NotificationCenter())
        model.store = store
        model.open(Self.id)
        let undo = UndoManager()
        model.deleteOpen(undo: undo)
        #expect(try store.meeting(id: Self.id) == nil)
        try await body(model, store, undo, stored)
    }

    @Test func aMeetingThatCannotBePutBackSaysSoAndCanBeTriedAgain() async throws {
        try await withDeletedMeeting { model, store, undo, stored in
            try store.restore(stored)
            undo.undo()
            #expect(model.error?.hasPrefix("The meeting could not be put back") == true)
            #expect(model.openID == nil)

            try store.deleteMeeting(id: Self.id)
            await Task {}.value
            #expect(undo.undoActionName == "Delete Meeting")
            try #require(undo.canUndo)
            undo.undo()
            #expect(model.error == nil)
            #expect(model.openID == Self.id)
            #expect(try store.storedMeeting(id: Self.id) == stored)
        }
    }
}
