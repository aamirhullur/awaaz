import AwaazCore
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

// ADR 0007 D99
@Suite struct TakeSearchStoreTests {
    static let start = 780_000_000.0

    static let pieces = [
        "plim", "Vorrel", "GRASK", "tarn", "100%", "a_b", "a\\b", "\"quoted\"", "it's", "caf\u{E9}",
        "CAF\u{C9}", "cafe\u{301}", "\u{130}stanbul", "stra\u{DF}e", "\u{645}\u{631}\u{62D}",
        "\u{6771}\u{4EAC}", "\u{1F600}", "\u{1F468}\u{200D}\u{1F469}", "%", "_", "\\", "*", "k",
        "\u{212A}",
    ]

    static let queries =
        pieces + [
            "vorrel", "VORREL", "k", "K", "%%", "a%b", "a__", "\\%", "\\\\", "'", "\"", "\u{E9}",
            "\u{C9}", "\u{301}", "e", "tarn ", "plim vorrel", "Notes", "notes", "quzz", "zz zz",
        ]

    static func seed(
        _ count: Int, into store: TakeStore, by random: inout SeededGenerator
    ) throws {
        func text() -> String {
            (0..<Int.random(in: 0...5, using: &random))
                .map { _ in pieces.randomElement(using: &random)! }.joined(separator: " ")
        }
        let rows = try (0..<count).map { index in
            let take = TakeRecord(
                startedAt: Date(
                    timeIntervalSinceReferenceDate: start
                        + Double(Int.random(in: 0..<count, using: &random))),
                durationMs: 1500, rawText: text(), finalText: text(), mode: .dictate,
                appName: [nil, "Notes", "caf\u{E9}"].randomElement(using: &random)!)
            return try TakeRow(
                take, createdAt: Date(timeIntervalSinceReferenceDate: start + Double(index)))
        }
        try store.queue.write { db in for row in rows { try row.insert(db) } }
    }

    static func wholeScan(
        _ store: TakeStore, _ query: String, limit: Int, before: Date
    ) throws -> [TakeRecord] {
        let pattern = TakeStore.likePattern(query)
        return try store.queue.read { db in
            try TakeRow.listed.filter(
                sql: """
                    startedAt < ? AND (finalText LIKE ? ESCAPE '\\' OR rawText LIKE ? ESCAPE '\\'
                        OR appName LIKE ? ESCAPE '\\')
                    """,
                arguments: [before.timeIntervalSinceReferenceDate, pattern, pattern, pattern]
            )
            .order(sql: "startedAt DESC, createdAt DESC").limit(limit)
            .fetchAll(db).map { try $0.record() }
        }
    }

    @Test(arguments: [0, 1, 500, 1201])
    func aSearchInSlicesFindsWhatOneScanFinds(count: Int) async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var random = SeededGenerator(seed: UInt64(count) + 7)
            try Self.seed(count, into: store, by: &random)
            let all = try store.takes(limit: count + 1).map(\.id)
            for query in Self.queries {
                for limit in [Int.random(in: 1...60, using: &random), count + 1] {
                    let before = Date(
                        timeIntervalSinceReferenceDate: Self.start
                            + Double(Int.random(in: 0...(count + 1), using: &random)))
                    let expected = try Self.wholeScan(store, query, limit: limit, before: before)
                    let found = try await store.takes(
                        matching: query, limit: limit, before: before)
                    #expect(found == expected, "\(query), limit \(limit)")
                    guard limit > count else { continue }
                    let byID = try store.takes(all, matching: query, before: before)
                    #expect(byID == expected, "\(query), by id")
                    let inMemory = try store.takes(limit: count + 1, before: before).filter {
                        [$0.finalText, $0.rawText, $0.appName ?? ""].contains {
                            TakeStore.holds($0, query)
                        }
                    }
                    #expect(inMemory == expected, "\(query), in memory")
                }
            }
        }
    }

    @Test func takesThatStartedTogetherAreFoundOnceEach() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let count = TakeStore.searchSlice * 2 + 10
            try await store.queue.write { db in
                for index in 0..<count {
                    let take = TakeRecord(
                        startedAt: Date(
                            timeIntervalSinceReferenceDate: Self.start + (index < 20 ? 0 : 1)),
                        durationMs: 1500, rawText: "plim", finalText: "Plim.", mode: .dictate)
                    try TakeRow(
                        take,
                        createdAt: Date(
                            timeIntervalSinceReferenceDate: Self.start + Double(index % 7))
                    ).insert(db)
                }
            }
            let before = Date(timeIntervalSinceReferenceDate: Self.start + 2)
            let found = try await store.takes(matching: "plim", limit: count + 1, before: before)
            #expect(Set(found.map(\.id)).count == count)
            #expect(
                try found == Self.wholeScan(store, "plim", limit: count + 1, before: before))
        }
    }

    @Test func aSearchLetsGoOfTheStoreAfterEverySlice() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var random = SeededGenerator(seed: 3)
            let count = TakeStore.searchSlice * 3 + 1
            try Self.seed(count, into: store, by: &random)
            let accesses = Accesses()
            try store.queue.read { db in
                db.trace { event in
                    if "\(event)".hasPrefix("BEGIN") { accesses.count.withLock { $0 += 1 } }
                }
            }
            let found = try await store.takes(
                matching: "quzz", limit: 201, before: .distantFuture)
            #expect(found.isEmpty)
            #expect(accesses.count.withLock { $0 } >= 3)
        }
    }

    static func plain(_ start: Double, _ text: String) -> TakeRecord {
        TakeRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: start), durationMs: 1500,
            rawText: text, finalText: text, mode: .dictate)
    }

    @Test(arguments: [1, 2, 7, 10])
    func takesChangedBetweenSlicesLoseAndRepeatNoOtherTake(size: Int) async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let takes = (0..<60).map { index in
                Self.plain(Self.start - Double(index / 4), index % 3 == 0 ? "tarn" : "plim")
            }
            try await store.queue.write { db in
                for (index, take) in takes.enumerated() {
                    try TakeRow(
                        take,
                        createdAt: Date(timeIntervalSinceReferenceDate: Self.start - Double(index))
                    ).insert(db)
                }
            }
            let changed = Mutex<Set<UUID>>([])
            let slices = Mutex(0)
            let found = try await store.takes(
                matching: "plim", limit: 100, before: .distantFuture, inSlicesOf: size
            ) { store in
                let round = slices.withLock { count in
                    count += 1
                    return count
                }
                let edge = min(round * size, 40)
                let gone = takes[(edge * 7) % 48]
                let back = takes[(edge * 5 + 1) % 48]
                let fixed = takes[(edge * 3 + 2) % 48]
                let new = Self.plain(Self.start - Double(edge / 4), "plim new")
                changed.withLock {
                    $0.formUnion([gone.id, back.id, fixed.id, new.id])
                    if round == 2 { $0.formUnion(takes[52...].map(\.id)) }
                }
                try store.delete(id: gone.id)
                if try store.take(id: back.id) != nil {
                    try store.delete(id: back.id)
                    try store.save(back, audio: nil)
                }
                if try store.take(id: fixed.id) != nil {
                    try store.update(id: fixed.id, finalText: round % 2 == 0 ? "plim" : "tarn")
                }
                try store.save(new, audio: nil)
                if round == 2 { try store.deleteTakes(startedBefore: takes[52].startedAt) }
            }
            #expect(slices.withLock { $0 } > 3)
            #expect(Set(found.map(\.id)).count == found.count)
            #expect(found.map(\.startedAt) == found.map(\.startedAt).sorted(by: >))
            let still = takes.filter { take in
                take.finalText == "plim" && !changed.withLock { $0.contains(take.id) }
            }
            #expect(!still.isEmpty)
            #expect(Set(still.map(\.id)).isSubset(of: found.map(\.id)))
            let again = try await store.takes(
                matching: "plim", limit: 100, before: .distantFuture, inSlicesOf: size
            ) { _ in }
            #expect(
                try again == Self.wholeScan(store, "plim", limit: 100, before: .distantFuture))
        }
    }

    @Test func moreTakesThanAQueryHoldsVariablesAreReadByID() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let take = Self.plain(Self.start, "plim")
            try store.save(take, audio: nil)
            let ids = (0..<100_000).map { _ in UUID() } + [take.id]
            let found = try store.takes(ids, matching: "plim", before: .distantFuture)
            #expect(found.map(\.id) == [take.id])
        }
    }

    @Test func theStoreIsWantedWhileAnAccessRunsOrWaits() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            #expect(!store.queue.isWanted)
            #expect(try store.queue.read { _ in store.queue.isWanted })
            #expect(!store.queue.isWanted)
            #expect(throws: CancellationError.self) {
                try store.queue.read { _ in throw CancellationError() }
            }
            #expect(!store.queue.isWanted)
        }
    }

    @Test func aCancelledSearchReadsNothingMore() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.save(TakeStoreTests.record(), audio: nil)
            let search = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await store.takes(matching: "hello", limit: 1, before: .distantFuture)
            }
            await #expect(throws: CancellationError.self) { try await search.value }
        }
    }

    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    final class Accesses: Sendable {
        let count = Mutex(0)
    }
}
