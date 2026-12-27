import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

// ADR 0007 D124
@Suite struct RetentionHoldsTests {
    typealias Contents = [String: [[DatabaseValue]]]

    static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)
    static let said = "vorrelgrask"
    static let kills = 12
    static let finished: Int32 = 3

    final class Commits: TransactionObserver, Sendable {
        private struct Counts {
            var rows = 0
            var each: [Int] = []
        }

        private let counts = Mutex(Counts())
        private let table: String
        private let committed: @Sendable (Int) -> Void

        init(of table: String = "takes", committed: @escaping @Sendable (Int) -> Void = { _ in }) {
            self.table = table
            self.committed = committed
        }

        var rowsPerCommit: [Int] { counts.withLock { $0.each } }

        func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
            if case .delete(let table) = eventKind { table == self.table } else { false }
        }

        func databaseDidChange(with event: DatabaseEvent) {
            counts.withLock { $0.rows += 1 }
        }

        func databaseDidCommit(_ db: Database) {
            let commits = counts.withLock { counts in
                if counts.rows > 0 { counts.each.append(counts.rows) }
                counts.rows = 0
                return counts.each.count
            }
            committed(commits)
        }

        func databaseDidRollback(_ db: Database) { counts.withLock { $0.rows = 0 } }
    }

    static func take(_ index: Int, startedAt: Date) -> TakeRecord {
        TakeRecord(
            startedAt: startedAt, durationMs: 1000,
            rawText: Array(repeating: said, count: 60).joined(separator: " "),
            finalText: "\(said) \(index)", mode: .dictate, appName: "Notes")
    }

    static func open(_ folder: URL, _ key: DataKey) throws -> TakeStore {
        try TakeStore(directory: folder, custody: InMemoryKeyCustody(key: key))
    }

    @discardableResult
    static func fill(_ store: TakeStore, takes: Int) throws -> [TakeRecord] {
        let records = (0..<takes).map { index in
            take(index, startedAt: day.addingTimeInterval(Double(index / 2)))
        }
        for (index, record) in records.enumerated() {
            try store.save(record, audioData: index % 5 == 4 ? nil : Data(said.utf8))
            if index % 3 == 0 {
                try store.recordFixOutcome(
                    FixOutcome(
                        takeID: record.id, kind: .learned, pasted: said, typed: said, at: day))
            }
            try store.recordPendingFix(
                PendingFix(heard: said, written: "Vorrel", takeID: record.id, at: day))
        }
        try store.recordFixOutcome(
            FixOutcome(
                takeID: UUID(), kind: .addedWord, pasted: said, typed: said,
                at: day.addingTimeInterval(-1)))
        try store.addWord("Drellick")
        try addMeetings(to: store)
        return records
    }

    static func addMeetings(to store: TakeStore) throws {
        let states: [MeetingRecord.State] = [.ready, .recording, .ready, .sorting, .ready, .ready]
        for (index, state) in states.enumerated() {
            let meeting = MeetingStoreTests.meeting(
                startedAt: day.addingTimeInterval(Double(index / 2) * 20), state: state)
            let speaker = MeetingSpeakerRecord(label: 1, name: said, nameSource: .meet)
            try store.createMeeting(meeting, speakers: [speaker])
            for line in 0..<20 {
                try store.appendLine(
                    to: meeting.id, track: .call, speakerID: speaker.id, start: Double(line),
                    end: Double(line) + 1, heard: said, text: said)
            }
            try store.addMeetingNames([MeetingName(name: said, source: .meet)], to: meeting.id)
            try store.addBookmark(at: 0.5, to: meeting.id)
        }
    }

    static func deleteInOneTransaction(
        _ store: TakeStore, startedBefore date: Date, keeping kept: UUID?
    ) throws {
        let arguments: StatementArguments = [date.timeIntervalSinceReferenceDate, kept?.uuidString]
        try store.queue.write { db in
            let gone = "SELECT id FROM takes WHERE startedAt < ? AND id IS NOT ?"
            try db.execute(
                sql: "DELETE FROM fix_outcomes WHERE takeID IN (\(gone))", arguments: arguments)
            try db.execute(
                sql: "DELETE FROM takes WHERE startedAt < ? AND id IS NOT ?", arguments: arguments)
            try db.execute(
                sql: """
                    DELETE FROM fix_outcomes
                    WHERE at < ? AND takeID NOT IN (SELECT id FROM takes)
                    """,
                arguments: [date.timeIntervalSinceReferenceDate])
            try db.execute(
                sql: """
                    DELETE FROM meetings
                    WHERE startedAt < ? AND state NOT IN ('recording', 'sorting')
                    """,
                arguments: [date.timeIntervalSinceReferenceDate])
        }
        try store.removeUnclaimedAudio()
    }

    static func contents(of store: TakeStore) throws -> Contents {
        try store.queue.read { db in
            let tables = try String.fetchAll(
                db, sql: "SELECT name FROM main.sqlite_master WHERE type = 'table'")
            return try Dictionary(
                uniqueKeysWithValues: tables.map { table in
                    let rows = try Row.fetchAll(
                        db, sql: "SELECT rowid, * FROM main.\"\(table)\" ORDER BY rowid")
                    return (table, rows.map { Array($0.databaseValues) })
                })
        }
    }

    static func audio(of store: TakeStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            atPath: store.directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
        ).sorted()
    }

    @Test func noCommitDeletesMoreThanAFewTakes() throws {
        try withTemporaryDirectory { directory in
            let store = try Self.open(directory, .random())
            try Self.fill(store, takes: 260)
            let commits = Commits()
            try store.queue.write {
                $0.add(transactionObserver: commits, extent: .databaseLifetime)
            }
            #expect(try store.deleteTakes(startedBefore: Self.day.addingTimeInterval(120)) == 240)
            #expect(commits.rowsPerCommit.reduce(0, +) == 240)
            #expect((commits.rowsPerCommit.max() ?? 0) <= 50)
            #expect(try store.takes(limit: 100).count == 20)
        }
    }

    @Test func meetingsGoOneAtATimeWithAllThatIsStoredForThem() throws {
        try withTemporaryDirectory { directory in
            let store = try Self.open(directory, .random())
            let states: [MeetingRecord.State] = [
                .ready, .recording, .ready, .sorting, .ready, .ready,
            ]
            let meetings = states.enumerated().map { index, state in
                MeetingStoreTests.meeting(
                    startedAt: Self.day.addingTimeInterval(Double(index)), state: state)
            }
            for meeting in meetings {
                let speaker = MeetingSpeakerRecord(label: 1, name: Self.said, nameSource: .meet)
                try store.createMeeting(meeting, speakers: [speaker])
                try store.appendLine(
                    to: meeting.id, track: .call, speakerID: speaker.id, start: 0, end: 1,
                    heard: Self.said, text: Self.said)
            }
            let commits = Commits(of: "meetings")
            try store.queue.write {
                $0.add(transactionObserver: commits, extent: .databaseLifetime)
            }
            #expect(try store.deleteMeetings(startedBefore: Self.day.addingTimeInterval(5)) == 3)
            #expect(commits.rowsPerCommit == [1, 1, 1])
            let left = [meetings[1], meetings[3], meetings[5]].map(\.id.uuidString)
            let rows = try store.queue.read { db in
                (
                    try String.fetchAll(db, sql: "SELECT id FROM meetings ORDER BY startedAt"),
                    try String.fetchAll(db, sql: "SELECT meetingID FROM meeting_lines ORDER BY id"),
                    try String.fetchAll(
                        db, sql: "SELECT meetingID FROM meeting_speakers ORDER BY rowid")
                )
            }
            #expect(rows.0 == left)
            #expect(rows.1 == left)
            #expect(rows.2 == left)
        }
    }

    struct Case: Sendable {
        let takes: Int
        let before: Double
        var keeping: Int?
    }

    @Test(arguments: [
        Case(takes: 0, before: 10), Case(takes: 1, before: 10), Case(takes: 1, before: -10),
        Case(takes: 1, before: 10, keeping: 0), Case(takes: 130, before: 30),
        Case(takes: 130, before: 0.5), Case(takes: 130, before: 1000),
        Case(takes: 130, before: 1000, keeping: 0), Case(takes: 130, before: 1000, keeping: 129),
        Case(takes: 130, before: 40, keeping: 61),
    ])
    func whatIsLeftIsWhatOneTransactionLeft(of example: Case) throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let folder = directory.appending(path: "new")
            let store = try Self.open(folder, key)
            let takes = try Self.fill(store, takes: example.takes)
            try store.close()
            let copy = directory.appending(path: "old")
            try FileManager.default.copyItem(at: folder, to: copy)

            let cutoff = Self.day.addingTimeInterval(example.before)
            let kept = example.keeping.map { takes[$0].id }
            let new = try Self.open(folder, key)
            let old = try Self.open(copy, key)
            let count = try new.countTakes(startedBefore: cutoff, keeping: kept)
            try new.deleteMeetings(startedBefore: cutoff)
            #expect(try new.deleteTakes(startedBefore: cutoff, keeping: kept) == count)
            try Self.deleteInOneTransaction(old, startedBefore: cutoff, keeping: kept)
            let isSame = try Self.contents(of: new) == Self.contents(of: old)
            #expect(isSame)
            #expect(try Self.audio(of: new) == Self.audio(of: old))
        }
    }

    @Test func theOldestGoFirstAndEveryStepLeavesWholeTakes() throws {
        try withTemporaryDirectory { directory in
            let store = try Self.open(directory, .random())
            let takes = try Self.fill(store, takes: 130)
            let commits = Commits()
            try store.queue.write {
                $0.add(transactionObserver: commits, extent: .databaseLifetime)
            }
            _ = try store.deleteTakes(startedBefore: Self.day.addingTimeInterval(20))
            #expect(try Set(store.takes(limit: 200).map(\.id)) == Set(takes[40...].map(\.id)))
            #expect(commits.rowsPerCommit.reduce(0, +) == 40)
        }
    }

    @Test func aStoreClosedMeanwhileStopsThePassAndTheNextOneEndsIt() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let store = try Self.open(directory, key)
            let takes = try Self.fill(store, takes: 200)
            let closed = DispatchSemaphore(value: 0)
            let commits = Commits { commits in
                guard commits == 1 else { return }
                Thread.detachNewThread {
                    try? store.close()
                    closed.signal()
                }
                while !store.queue.isClosing { sched_yield() }
            }
            try store.queue.write {
                $0.add(transactionObserver: commits, extent: .databaseLifetime)
            }
            let cutoff = Self.day.addingTimeInterval(1000)
            #expect(throws: TakeStoreError.closed) {
                try store.deleteTakes(startedBefore: cutoff, keeping: takes[199].id)
            }
            closed.wait()

            let again = try Self.open(directory, key)
            let left = try again.takes(limit: 300).count
            #expect(left > 1 && left < 200)
            #expect(
                try again.deleteTakes(startedBefore: cutoff, keeping: takes[199].id) == left - 1)
            #expect(try again.takes(limit: 300).map(\.id) == [takes[199].id])
        }
    }

    @Test func whatIsPastKeepingLeavesNoWordInTheFile() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let store = try Self.open(directory, key)
            try Self.fill(store, takes: 130)
            try store.queue.write { db in
                for table in ["pending_fixes", "meetings"] {
                    try db.execute(sql: "DELETE FROM \(table)")
                }
            }
            let file = directory.appending(path: TakeStore.databaseName)
            let isThere = try DecryptedPages.read(file, key: key).contains(Data(Self.said.utf8))
            try #require(isThere)
            _ = try store.deleteTakes(startedBefore: Self.day.addingTimeInterval(1000))
            let isGone = try !DecryptedPages.read(file, key: key).contains(Data(Self.said.utf8))
            #expect(isGone)
            #expect(try Self.audio(of: store).isEmpty)
        }
    }

    @Test func aPassKilledAtAnyMomentLeavesWholeTakesAndTheNextOneEndsIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-retention-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = DataKey.random()
        let start = directory.appending(path: "start")
        let store = try Self.open(start, key)
        let takes = try Self.fill(store, takes: 200)
        try store.close()
        let cutoff = Self.day.addingTimeInterval(90)
        let done = directory.appending(path: "done")
        try FileManager.default.copyItem(at: start, to: done)
        let whole = try Self.open(done, key)
        let began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        try whole.deleteMeetings(startedBefore: cutoff)
        _ = try whole.deleteTakes(startedBefore: cutoff)
        let took = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - began
        let after = try Self.contents(of: whole)

        var killed = 0
        var halfway = 0
        for round in 0..<Self.kills {
            let folder = directory.appending(path: "\(round)")
            try FileManager.default.copyItem(at: start, to: folder)
            defer { try? FileManager.default.removeItem(at: folder) }
            let result = try await #require(processExitsWith: .failure) {
                [
                    path = folder.path(percentEncoded: false) as String, key = key.data as Data,
                    cutoff = cutoff as Date,
                    delay = UInt64.random(in: 0...(took * 5 / 4)) as UInt64
                ] in
                let store = try RetentionHoldsTests.open(
                    URL(filePath: path, directoryHint: .isDirectory), try DataKey(data: key))
                let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + delay
                Thread.detachNewThread {
                    while clock_gettime_nsec_np(CLOCK_UPTIME_RAW) < end {}
                    raise(SIGKILL)
                }
                try store.deleteMeetings(startedBefore: cutoff)
                _ = try store.deleteTakes(startedBefore: cutoff)
                _exit(RetentionHoldsTests.finished)
            }
            switch result.exitStatus {
            case ExitStatus.signal(SIGKILL): killed += 1
            case .exitCode(Self.finished): break
            default: Issue.record("the child ended with \(result.exitStatus)")
            }
            let left = try Self.open(folder, key)
            let check = try left.queue.read {
                try String.fetchOne($0, sql: "PRAGMA integrity_check")
            }
            #expect(check == "ok")
            let ids = try left.takes(limit: 300).map(\.id)
            let starts = try left.takes(limit: 300).map(\.startedAt)
            #expect(starts == takes.suffix(starts.count).reversed().map(\.startedAt))
            if ids.count < 200, ids.count > 20 { halfway += 1 }
            let there = Set(ids)
            for (index, take) in takes.enumerated() {
                let isThere = there.contains(take.id)
                #expect(try hasOutcome(take.id, in: left) == (isThere && index % 3 == 0))
                if isThere, index % 5 != 4 {
                    #expect(try left.audio(for: take.id) == Data(Self.said.utf8))
                }
            }
            #expect(try left.vocabulary().words == ["Drellick"])
            let lines = try left.queue.read { db in
                try Int.fetchAll(
                    db,
                    sql: """
                        SELECT (SELECT COUNT(*) FROM meeting_lines WHERE meetingID = meetings.id)
                        FROM meetings
                        """)
            }
            #expect(lines.count >= 2 && lines.allSatisfy { $0 == 20 })
            try left.deleteMeetings(startedBefore: cutoff)
            _ = try left.deleteTakes(startedBefore: cutoff)
            let isAfter = try Self.contents(of: left) == after
            #expect(isAfter)
            #expect(try Self.audio(of: left) == Self.audio(of: whole))
        }
        print("BENCH killed \(killed) of \(Self.kills), stopped halfway \(halfway)")
    }

    private func hasOutcome(_ id: UUID, in store: TakeStore) throws -> Bool {
        try !store.fixOutcomes(takes: [id]).isEmpty
    }
}
