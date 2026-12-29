import AwaazCore
import AwaazTestSupport
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0011 D144
@Suite struct HistorySearchChangesTests {
    static let word = "marrakesh"
    static let together = 7

    enum Change: CaseIterable {
        case saved, savedAndReadLater, deleted, putBack, fixedToMatch, fixedToMiss
        case expired, expiredAndReadLater, everythingDeleted
    }

    func withTakes(
        _ body: (HistoryModel, TakeStore, [TakeRecord]) async throws -> Void
    )
        async throws
    {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let takes = try Self.fill(store)
        let history = HistoryModel()
        history.store = store
        try await body(history, store, takes)
    }

    static func take(at start: Date, _ text: String) -> TakeRecord {
        TakeRecord(
            startedAt: start, durationMs: 2000, rawText: text, finalText: text, mode: .dictate,
            appBundleID: nil, appName: "Notes")
    }

    static func fill(_ store: TakeStore) throws -> [TakeRecord] {
        let newest = AppClock.calendar.startOfDay(for: AppClock.now).addingTimeInterval(-3600)
        let listed = HistoryModel.limit
        let takes = (0..<(listed + 4 * TakeStore.searchSlice)).map { index in
            let place = index < listed ? index : listed + (index - listed) / together
            return take(
                at: newest.addingTimeInterval(-Double(place) * 60),
                index % 25 == 0 ? "Marrakesh trip \(index)" : "take \(index)")
        }
        try store.queue.write { db in
            for (index, take) in takes.enumerated() {
                try TakeRow(take, createdAt: newest.addingTimeInterval(-Double(index))).insert(db)
            }
        }
        return takes
    }

    static func setRawText(_ text: String, of id: UUID, in store: TakeStore) throws {
        try store.queue.write { db in
            try db.execute(
                sql: "UPDATE takes SET rawText = ? WHERE id = ?", arguments: [text, id.uuidString])
        }
    }

    func expectFresh(_ history: HistoryModel, _ store: TakeStore) async throws {
        let fresh = HistoryModel()
        fresh.store = store
        fresh.query = history.query
        await fresh.search?.value
        #expect(history.filteredRows == fresh.filteredRows)
        #expect(history.found == fresh.found)
        #expect(history.foundHasOlder == fresh.foundHasOlder)
        #expect(history.outcomes == fresh.outcomes)
        #expect(!history.searchIsSlow)
        #expect(history.error == nil)
        let every = try store.takes(limit: .max).filter {
            $0.finalText.lowercased().contains(Self.word)
        }
        let shown = history.filteredRows.map(\.id)
        #expect(shown == every.prefix(shown.count).map(\.id))
        #expect(history.foundHasOlder == (every.count > shown.count))
    }

    @Test(arguments: Change.allCases)
    func aChangeInTheMiddleOfASearchEndsAsAFreshSearchDoes(_ change: Change) async throws {
        try await withTakes { history, store, takes in
            let slice = TakeStore.searchSlice
            let matching = takes[HistoryModel.limit + slice]
            let missing = takes[HistoryModel.limit + slice + 1]
            #expect(matching.finalText.hasPrefix("Marrakesh"))
            #expect(missing.finalText.hasPrefix("take"))
            let removed = change == .putBack ? history.delete(ids: [matching.id]) : []
            let firstSlice = try HeldRead(of: "BEGIN", in: store)

            history.query = Self.word
            let first = try #require(history.search)
            await firstSlice.started()
            #expect(firstSlice.releaseUntilTheNext())
            #expect(history.found.isEmpty)

            switch change {
            case .saved, .savedAndReadLater:
                try store.save(Self.take(at: AppClock.now, "Marrakesh again"), audioData: nil)
                try store.save(Self.take(at: missing.startedAt, "Marrakesh late"), audioData: nil)
                if change == .savedAndReadLater { await first.value }
                history.reload()
            case .deleted: _ = history.delete(ids: [matching.id, missing.id])
            case .putBack: history.restore(removed)
            case .fixedToMatch: history.setFinalText(id: missing.id, text: "Marrakesh after all")
            case .fixedToMiss:
                try Self.setRawText("Lisbon", of: matching.id, in: store)
                history.setFinalText(id: matching.id, text: "Lisbon after all")
            case .expired, .expiredAndReadLater:
                #expect(try store.deleteTakes(startedBefore: matching.startedAt) > slice)
                if change == .expiredAndReadLater { await first.value }
                history.reload()
            case .everythingDeleted: history.deleteAll()
            }
            await first.value
            await history.search?.value
            try await expectFresh(history, store)
        }
    }

    @Test func anEarlierSearchWhoseLastReadEndsLateNeverShowsItsAnswer() async throws {
        try await withTakes { history, store, _ in
            let lastRead = try HeldRead(of: "FROM fix_outcomes", in: store)
            history.query = "take"
            let earlier = try #require(history.search)
            await lastRead.started()
            history.query = Self.word
            lastRead.release()
            await earlier.value
            #expect(history.found.allSatisfy { $0.finalText.hasPrefix("Marrakesh") })
            await history.search?.value
            #expect(!history.found.isEmpty)
            try await expectFresh(history, store)
        }
    }

    @Test func everyKeyOfAFastTypistEndsAsAFreshSearchDoes() async throws {
        try await withTakes { history, store, _ in
            var typed = (1...Self.word.count).map { String(Self.word.prefix($0)) }
            typed += typed.reversed().dropFirst() + [Self.word]
            for (index, text) in typed.enumerated() {
                history.query = text
                if index % 3 == 0 { await Task.yield() }
                if index % 5 == 0 { await history.search?.value }
            }
            await history.search?.value
            try await expectFresh(history, store)
        }
    }

    nonisolated final class HeldRead: Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let next = DispatchSemaphore(value: 0)
        private let seen = Mutex(0)
        private let starts: AsyncStream<Void>

        init(of statement: String, in store: TakeStore) throws {
            let (starts, starting) = AsyncStream<Void>.makeStream()
            self.starts = starts
            try store.queue.read { db in
                db.trace { [self] event in
                    guard "\(event)".contains(statement) else { return }
                    let place = seen.withLock { seen in
                        seen += 1
                        return seen
                    }
                    if place == 1 {
                        starting.finish()
                        _ = gate.waitForRealWork()
                    } else if place == 2 {
                        next.signal()
                    }
                }
            }
        }

        func started() async {
            for await _ in starts {}
        }

        func release() { gate.signal() }

        func releaseUntilTheNext() -> Bool {
            release()
            return next.waitForRealWork()
        }
    }
}
