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
        let rows = try (0..<count).map { _ in
            let take = TakeRecord(
                startedAt: Date(
                    timeIntervalSinceReferenceDate: start
                        + Double(Int.random(in: 0..<count, using: &random))),
                durationMs: 1500, rawText: text(), finalText: text(), mode: .dictate,
                appName: [nil, "Notes", "caf\u{E9}"].randomElement(using: &random)!)
            return try TakeRow(
                take,
                createdAt: Date(
                    timeIntervalSinceReferenceDate: start
                        + Double(Int.random(in: 0..<count, using: &random))))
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
