import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D143
@Suite struct HistoryStoredTakeTests {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    final class Pair {
        let store: TakeStore
        let short = HistoryModel(center: NotificationCenter())
        let whole = HistoryModel(center: NotificationCenter())
        let directory: URL

        init() throws {
            directory = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-stored-take-tests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            short.store = store
            whole.store = store
        }

        func both(_ act: (HistoryModel) -> Void) {
            act(short)
            act(whole)
        }

        func save(_ take: TakeRecord) throws {
            try store.save(take, audioData: nil)
            takeStored(take)
        }

        func takeStored(_ take: TakeRecord) {
            short.reloadAfterTake(take.id)
            whole.reload()
        }

        func expectSame(_ step: String) {
            #expect(short.rows == whole.rows, "\(step)")
            #expect(short.filteredRows == whole.filteredRows, "\(step)")
            #expect(short.sections == whole.sections, "\(step)")
            #expect(
                short.sections.map(short.entries(of:)) == whole.sections.map(whole.entries(of:)),
                "\(step)")
            #expect(short.hasOlder == whole.hasOlder, "\(step)")
            #expect(short.found == whole.found, "\(step)")
            #expect(short.foundHasOlder == whole.foundHasOlder, "\(step)")
            #expect(short.outcomes == whole.outcomes, "\(step)")
            #expect(short.todayStats == whole.todayStats, "\(step)")
            #expect(short.weekStats == whole.weekStats, "\(step)")
            #expect(short.stats == whole.stats, "\(step)")
            #expect(short.chips == whole.chips, "\(step)")
            #expect(short.selection == whole.selection, "\(step)")
            #expect(short.shownDay == whole.shownDay, "\(step)")
            #expect(short.scrollRequest == whole.scrollRequest, "\(step)")
            #expect(short.hasStoredHistory == whole.hasStoredHistory, "\(step)")
            #expect(short.error == whole.error, "\(step)")
        }
    }

    static let calendar = Calendar.current
    static let noon = calendar.date(
        from: DateComponents(year: 2026, month: 10, day: 7, hour: 12))!

    static func take(
        _ index: Int, at start: Date, landed: Bool = true, text: String? = nil
    ) -> TakeRecord {
        let text = text ?? ["Move the plan.", "Yes.", "Look at the list again."][index % 3]
        return TakeRecord(
            startedAt: start, durationMs: 1000 + index % 7 * 900, rawText: text.lowercased(),
            finalText: text, mode: .dictate, appName: ["Notes", "Editor", nil][index % 3],
            receipt: landed ? Receipt(appName: "Notes", text: text) : nil)
    }

    func withPair(
        takes count: Int, spacing: Double, newest: Date = noon, _ body: (Pair) async throws -> Void
    ) async throws {
        try await AppClock.freeze(at: Self.noon, calendar: Self.calendar) {
            let pair = try Pair()
            defer { try? FileManager.default.removeItem(at: pair.directory) }
            for index in 0..<count {
                try pair.store.save(
                    Self.take(index, at: newest.addingTimeInterval(-Double(index) * spacing)),
                    audioData: nil)
            }
            pair.both { $0.reload() }
            try await body(pair)
        }
    }

    @Test func aStoredTakeLeavesTheOlderRowsUnread() async throws {
        try await withPair(takes: 260, spacing: 3600) { pair in
            pair.short.loadOlder()
            #expect(pair.short.rows.count == 260)
            let old = try #require(pair.short.rows.last)
            try pair.store.update(id: old.id, finalText: "changed with no word to the history")
            for index in 1...3 {
                let take = Self.take(index, at: Self.noon.addingTimeInterval(Double(index)))
                try pair.store.save(take, audioData: nil)
                pair.short.reloadAfterTake(take.id)
                #expect(pair.short.rows.first?.id == take.id)
                #expect(pair.short.rows.count == 260 + index)
                #expect(pair.short.rows.last == old, "the oldest row was read again")
            }
            pair.short.reload()
            #expect(pair.short.rows.last?.finalText == "changed with no word to the history")
        }
    }

    @Test func aChangeNobodyReportedIsFoundByTheCount() async throws {
        try await withPair(takes: 260, spacing: 3600) { pair in
            pair.both { $0.loadOlder() }
            let old = pair.short.rows[200]
            try pair.store.delete(id: old.id)
            try pair.save(Self.take(1, at: Self.noon.addingTimeInterval(1)))
            pair.expectSame("a take deleted unreported")
            try pair.save(Self.take(2, at: old.startedAt.addingTimeInterval(7)))
            pair.expectSame("a take stored out of order")
        }
    }

    @Test func aTakeOlderThanTheWholeListShowsThereIsMore() async throws {
        try await withPair(takes: 260, spacing: 3600) { pair in
            pair.both { $0.loadOlder() }
            #expect(!pair.short.hasOlder)
            try pair.save(Self.take(1, at: Self.noon.addingTimeInterval(-400 * 3600)))
            pair.expectSame("a take older than the list")
            #expect(pair.short.hasOlder)
        }
    }

    @Test func aLateReceiptOnTheOlderOfTwoTakesShows() async throws {
        try await withPair(takes: 260, spacing: 3600) { pair in
            pair.both { $0.loadOlder() }
            let older = Self.take(1, at: Self.noon.addingTimeInterval(1), landed: false)
            let newer = Self.take(2, at: Self.noon.addingTimeInterval(2))
            for take in [older, newer] { try pair.store.save(take, audioData: nil) }
            pair.takeStored(newer)
            #expect(pair.short.rows[1].id == older.id)
            #expect(pair.short.rows[1].didNotLand)
            try pair.store.update(id: older.id, receipt: Receipt(appName: "Mail", text: "late"))
            pair.takeStored(older)
            pair.expectSame("the older of two takes")
            #expect(!pair.short.rows[1].didNotLand)
        }
    }

    @Test func takesThatStartedTogetherKeepTheStoresOrder() async throws {
        try await withPair(takes: 230, spacing: 3600) { pair in
            pair.both { $0.loadOlder() }
            let start = Self.noon.addingTimeInterval(5)
            for index in 0..<4 {
                let take = Self.take(index, at: start)
                try pair.store.save(take, audioData: nil)
                guard index != 1 else { continue }
                pair.takeStored(take)
                pair.expectSame("take \(index) at one start time")
            }
            #expect(pair.short.rows.prefix(4).allSatisfy { $0.startedAt == start })
        }
    }

    @Test func theFirstTakeAfterMidnightReadsTheWholeList() async throws {
        try await withPair(takes: 260, spacing: 60) { pair in
            #expect(pair.short.rows.count == 260)
            let morning = Self.noon.addingTimeInterval(18 * 3600)
            try await AppClock.freeze(at: morning, calendar: Self.calendar) {
                try pair.save(Self.take(1, at: morning))
                pair.expectSame("the first take of a day")
                #expect(pair.short.rows.count == HistoryModel.limit)
            }
        }
    }

    @Test(arguments: [0, 1, 199, 200, 201]) func aListOfAnySizeTakesInAStoredTake(
        count: Int
    ) async throws {
        try await withPair(takes: count, spacing: 60) { pair in
            for index in 1...3 {
                try pair.save(Self.take(index, at: Self.noon.addingTimeInterval(Double(index))))
                pair.expectSame("take \(index) over \(count)")
            }
        }
    }

    @Test(arguments: [1, 2, 3, 4] as [UInt64]) func anyRunOfChangesEndsAsAWholeReadDoes(
        seed: UInt64
    ) async throws {
        try await withPair(
            takes: 280, spacing: 2700, newest: Self.noon.addingTimeInterval(-20 * 3600)
        ) { pair in
            var dice = Seeded(state: seed)
            var clock = Self.noon.addingTimeInterval(-3600)
            let store = pair.store
            pair.both { $0.loadOlder() }
            for step in 0..<60 {
                let picked = pair.whole.rows.randomElement(using: &dice)
                var did = "store"
                switch Int.random(in: 0..<24, using: &dice) {
                case 0:
                    did = "store out of order"
                    let start = clock.addingTimeInterval(
                        -Double.random(in: 1...90_000, using: &dice))
                    try pair.save(Self.take(step, at: start))
                case 1:
                    did = "fix"
                    guard let picked else { continue }
                    try store.update(id: picked.id, finalText: "Fixed \(step).")
                    pair.both { $0.reload() }
                case 2:
                    did = "delete and undo"
                    guard let picked else { continue }
                    let removed = pair.short.delete(ids: [picked.id])
                    pair.whole.selection.remove(picked.id)
                    pair.whole.reload()
                    pair.expectSame("seed \(seed), step \(step), delete")
                    pair.short.restore(removed)
                    pair.whole.reload()
                    pair.whole.selection = pair.short.selection
                case 3:
                    did = "late receipt"
                    guard let picked else { continue }
                    try store.update(id: picked.id, receipt: Receipt(appName: "Mail", text: "late"))
                    pair.both { $0.reload() }
                case 4:
                    did = "fix outcome"
                    guard let picked else { continue }
                    try store.recordFixOutcome(
                        FixOutcome(takeID: picked.id, kind: .learned, pasted: "a", typed: "b"))
                    pair.both { $0.reload() }
                case 5:
                    did = "prune"
                    guard let last = pair.whole.rows.last else { continue }
                    try store.deleteTakes(startedBefore: last.startedAt.addingTimeInterval(9000))
                    pair.both { $0.reload() }
                case 6:
                    did = "chip"
                    let filters: [HistoryFilter] = [.app("Notes"), .missed, .all]
                    let filter = filters.randomElement(using: &dice) ?? .all
                    pair.both { $0.filter = filter }
                case 7:
                    did = "search"
                    pair.both { $0.query = $0.query.isEmpty ? "plan" : "" }
                case 8:
                    did = "select"
                    guard let picked else { continue }
                    pair.both { $0.select(picked.id, scroll: true) }
                case 9:
                    did = "day"
                    let days = Int.random(in: -3...3, using: &dice)
                    pair.both { $0.showDay(offsetBy: days) }
                case 10:
                    did = "older"
                    pair.both { $0.loadOlder() }
                case 11:
                    did = "store two, hear of the newer first"
                    let takes = (1...2).map {
                        Self.take(
                            step, at: clock.addingTimeInterval(Double($0)), landed: false,
                            text: "Said while the other was saved.")
                    }
                    clock.addTimeInterval(2)
                    for take in takes { try store.save(take, audioData: nil) }
                    pair.takeStored(takes[1])
                    pair.expectSame("seed \(seed), step \(step), the newer of two")
                    try store.update(
                        id: takes[0].id, receipt: Receipt(appName: "Mail", text: "late"))
                    pair.takeStored(takes[0])
                default:
                    clock.addTimeInterval([0, 1, 40, 4000].randomElement(using: &dice) ?? 1)
                    let take = Self.take(step, at: clock, landed: step % 4 != 0)
                    try store.save(take, audioData: nil)
                    if step % 5 == 0 {
                        try store.recordFixOutcome(
                            FixOutcome(
                                takeID: take.id, kind: .learned, pasted: "a", typed: "b"))
                    }
                    pair.takeStored(take)
                }
                pair.expectSame("seed \(seed), step \(step), \(did)")
            }
            pair.both { $0.deleteAll() }
            pair.expectSame("seed \(seed), delete all")
            try pair.save(Self.take(1, at: clock))
            pair.expectSame("seed \(seed), a take after delete all")
        }
    }
}
