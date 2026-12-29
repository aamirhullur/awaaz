import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0007 D73
@Suite struct TakePrunerTests {
    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func withPruner(
        _ body: (TakePruner, TakeStore, [TakeRecord]) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-pruner-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let takes = [40.0, 10, 2, 1.0 / 1440].map { days in
            TakeRecord(
                startedAt: Self.now.addingTimeInterval(-days * 86_400), durationMs: 1000,
                rawText: "hi", finalText: "Hi.", mode: .dictate, appBundleID: nil, appName: nil)
        }
        for take in takes {
            try store.save(take, audioData: Data("m4a".utf8))
        }
        let pruner = TakePruner()
        pruner.store = store
        try await AppClock.freeze(at: Self.now) {
            try await body(pruner, store, takes)
        }
    }

    func ids(in store: TakeStore) -> [UUID] {
        (try? store.takes(limit: 10).map(\.id)) ?? []
    }

    @Test(arguments: [
        (TakeRetention.forever, 4), (.thirtyDays, 3), (.sevenDays, 2), (.oneDay, 1),
    ])
    func aWindowKeepsTheTakesInsideIt(retention: TakeRetention, kept: Int) async throws {
        try await withPruner { pruner, store, takes in
            var reloads = 0
            pruner.pruned = { reloads += 1 }
            pruner.retention = retention
            #expect(pruner.count(for: retention) == 4 - kept)
            pruner.prune()
            await pruner.pruning?.value
            #expect(ids(in: store) == takes.suffix(kept).reversed().map(\.id))
            #expect(reloads == (kept < 4 ? 1 : 0))
        }
    }

    @Test(arguments: [TakeRetention.forever, .sevenDays])
    func aPruneDropsThePendingFixesTooOldToCount(retention: TakeRetention) async throws {
        try await withPruner { pruner, store, _ in
            let old = PendingFix(
                heard: "etme", written: "Aetme", takeID: UUID(),
                at: Self.now.addingTimeInterval(-31 * 86_400))
            let recent = PendingFix(
                heard: "post grass", written: "Postgres", takeID: UUID(),
                at: Self.now.addingTimeInterval(-29 * 86_400))
            try store.recordPendingFix(old)
            try store.recordPendingFix(recent)
            pruner.retention = retention
            pruner.prune()
            await pruner.pruning?.value
            #expect(try store.pendingFixes() == [recent])
        }
    }

    // ADR 0007 D109
    @Test func meetingsPastTheirKeepingGoAndOneStillRecordingStays() async throws {
        try await withPruner { pruner, store, _ in
            let ended = try [40.0, 10, 2].map { days in
                let meeting = MeetingRecord(
                    startedAt: Self.now.addingTimeInterval(-days * 86_400), locale: "en_US")
                try store.createMeeting(meeting)
                try store.endMeeting(
                    id: meeting.id, at: meeting.startedAt.addingTimeInterval(600), state: .ready)
                return meeting
            }
            let recording = MeetingRecord(
                startedAt: Self.now.addingTimeInterval(-40 * 86_400), locale: "en_US")
            try store.createMeeting(recording)
            pruner.prune()
            await pruner.pruning?.value
            #expect(try store.meetings(limit: 10).count == 4)
            pruner.meetingRetention = .sevenDays
            pruner.prune()
            await pruner.pruning?.value
            let left = try store.meetings(limit: 10).map(\.meeting.id)
            #expect(Set(left) == [ended[2].id, recording.id])
            #expect(ids(in: store).count == 4)
        }
    }

    @Test func expiringTheLastMeetingRefreshesPrivacyActions() async throws {
        try await withPruner { pruner, store, _ in
            try store.deleteTakes(startedBefore: .distantFuture)
            let meeting = MeetingRecord(
                startedAt: Self.now.addingTimeInterval(-10 * 86_400), locale: "en_US")
            try store.createMeeting(meeting)
            try store.endMeeting(
                id: meeting.id, at: meeting.startedAt.addingTimeInterval(600), state: .ready)
            let history = HistoryModel()
            history.store = store
            pruner.pruned = { history.reload() }
            try #require(history.hasStoredHistory)

            pruner.meetingRetention = .sevenDays
            pruner.prune()
            await pruner.pruning?.value

            #expect(try store.meetings(limit: 1).isEmpty)
            #expect(!history.hasStoredHistory)
        }
    }

    @Test func expiringTheLastPendingFixRefreshesPrivacyActions() async throws {
        try await withPruner { pruner, store, _ in
            try store.deleteTakes(startedBefore: .distantFuture)
            try store.recordPendingFix(
                PendingFix(
                    heard: "etme", written: "Aetme", takeID: UUID(),
                    at: Self.now.addingTimeInterval(-31 * 86_400)))
            let history = HistoryModel()
            history.store = store
            pruner.pruned = { history.reload() }
            try #require(history.hasStoredHistory)

            pruner.prune()
            await pruner.pruning?.value

            #expect(try store.pendingFixes().isEmpty)
            #expect(!history.hasStoredHistory)
        }
    }

    // ADR 0007 D124
    @Test(arguments: [(TakeRetention.sevenDays, TakeRetention.forever), (.forever, .sevenDays)])
    func aPruneThatFailsStillReloadsTheList(
        takes: TakeRetention, meetings: TakeRetention
    ) async throws {
        try await withPruner { pruner, store, _ in
            var reloads = 0
            pruner.pruned = { reloads += 1 }
            pruner.retention = takes
            pruner.meetingRetention = meetings
            try store.close()
            pruner.prune()
            await pruner.pruning?.value
            #expect(reloads == 1, "it may have deleted some before it failed")
        }
    }

    @Test func dontKeepLeavesTheTakeStoredLastUntilQuit() async throws {
        try await withPruner { pruner, store, takes in
            pruner.retention = .dontKeep
            #expect(pruner.count(for: .dontKeep) == 4)
            pruner.stored(takes[3].id)
            await pruner.pruning?.value
            #expect(ids(in: store) == [takes[3].id])
            #expect(pruner.count(for: .dontKeep) == 0)
            pruner.pruneAtQuit()
            #expect(ids(in: store).isEmpty)
        }
    }

    @Test func aTakeInFlightHoldsThePruneOff() async throws {
        try await withPruner { pruner, store, takes in
            var inFlight = true
            pruner.isTakeInFlight = { inFlight }
            pruner.retention = .oneDay
            pruner.prune()
            #expect(pruner.pruning == nil)
            #expect(ids(in: store).count == 4)
            inFlight = false
            pruner.stored(takes[3].id)
            await pruner.pruning?.value
            #expect(ids(in: store).count == 1)
        }
    }

    @Test func quittingOnlyDeletesUnderDontKeep() async throws {
        try await withPruner { pruner, store, _ in
            pruner.retention = .oneDay
            pruner.pruneAtQuit()
            #expect(ids(in: store).count == 4)
        }
    }
}
