import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct TakeSliceBench {
    typealias Kit = DatabaseBenchKit

    nonisolated struct Plan: Sendable {
        var size: Int
        var pause: UInt32
        var name: String { "\(size) takes, \(pause) us when wanted" }
    }

    nonisolated static let plans = [
        Plan(size: 500, pause: 100), Plan(size: 1000, pause: 100), Plan(size: 2000, pause: 100),
    ]

    nonisolated static func search(
        _ store: TakeStore, _ query: String, before: Date, _ plan: Plan
    ) async throws -> [TakeRecord] {
        try await store.takes(
            matching: query, limit: 201, before: before, inSlicesOf: plan.size
        ) { store in
            if store.queue.isWanted { usleep(plan.pause) }
        }
    }

    nonisolated enum Way: String, CaseIterable, Sendable {
        case whole, asShipped, cached, oneHop, oneHopCached, oneHopCachedThousand
    }

    nonisolated static func slice(
        _ store: TakeStore, _ query: String, limit: Int, before: Double, size: Int, cached: Bool
    ) throws -> (takes: [TakeRecord], start: Double?) {
        try store.queue.read { db in
            let edge = """
                SELECT startedAt FROM takes WHERE startedAt < ?
                ORDER BY startedAt DESC LIMIT 1 OFFSET ?
                """
            let start =
                cached
                ? try Double.fetchOne(
                    db.cachedStatement(sql: edge), arguments: [before, size - 1])
                : try Double.fetchOne(db, sql: edge, arguments: [before, size - 1])
            let like = TakeStore.likePattern(query)
            let listed = TakeRow.listed.filter(
                sql: """
                    startedAt < ? AND startedAt >= ? AND (finalText LIKE ? ESCAPE '\\'
                    OR rawText LIKE ? ESCAPE '\\' OR appName LIKE ? ESCAPE '\\')
                    """, arguments: [before, start ?? -1e18, like, like, like]
            ).order(sql: "startedAt DESC, createdAt DESC").limit(limit)
            guard cached else { return (try listed.fetchAll(db).map { try $0.record() }, start) }
            let statement = try db.cachedStatement(
                sql: text.withLock { text in
                    if text.isEmpty { text = try listed.makePreparedRequest(db).statement.sql }
                    return text
                })
            return (
                try TakeRow.fetchAll(
                    statement, arguments: [before, start ?? -1e18, like, like, like, limit]
                ).map { try $0.record() }, start
            )
        }
    }

    nonisolated static let text = Mutex("")

    nonisolated static func run(
        _ way: Way, _ store: TakeStore, before: Date
    ) async throws -> [TakeRecord] {
        let query = "quzzt"
        switch way {
        case .whole:
            return try await store.onQueue {
                try TakeSearchBenchmark.wholeScan($0, query, limit: 201, before: before)
            }
        case .asShipped:
            return try await store.takes(matching: query, limit: 201, before: before)
        case .cached:
            var end: Double? = before.timeIntervalSinceReferenceDate
            while let before = end {
                end = try await store.onQueue {
                    try slice($0, query, limit: 201, before: before, size: 500, cached: true).start
                }
            }
            return []
        case .oneHop, .oneHopCached, .oneHopCachedThousand:
            let size = way == .oneHopCachedThousand ? 1000 : 500
            return try await store.onQueue { store in
                var end: Double? = before.timeIntervalSinceReferenceDate
                while let before = end {
                    end = try slice(
                        store, query, limit: 201, before: before, size: size,
                        cached: way != .oneHop
                    ).start
                }
                return []
            }
        }
    }

    @Test(arguments: [20_000]) func overhead(count: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        _ = try Kit.seedTakes(count, into: store, now: AppClock.now)
        let before = AppClock.now
        var times = Way.allCases.map { _ in [Double]() }
        for round in 0..<60 {
            for step in Way.allCases.indices {
                let index = (step + round) % Way.allCases.count
                let start = TakeSearchBenchmark.now()
                _ = try await Self.run(Way.allCases[index], store, before: before)
                times[index].append(TakeSearchBenchmark.now() - start)
            }
        }
        for (way, times) in zip(Way.allCases, times) {
            Self.say(count, way.rawValue, "answer", times)
        }
        try store.close()
    }

    @Test(arguments: [20_000, 100_000]) func slices(count: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        let ids = try Kit.seedTakes(count, into: store, now: AppClock.now)
        let history = HistoryModel()
        history.store = store
        let before = try #require(history.rows.last?.startedAt)
        let rounds = count > 50_000 ? 7 : 25

        for typed in ["quzzt", "grask the", "drellick"] {
            var old: [Double] = []
            var new: [Double] = []
            for _ in 0..<rounds {
                var start = TakeSearchBenchmark.now()
                let rows = try TakeSearchBenchmark.wholeScan(
                    store, typed, limit: 201, before: before
                ).map(HistoryRow.init)
                old.append(TakeSearchBenchmark.now() - start)
                history.query = ""
                history.reload()
                start = TakeSearchBenchmark.now()
                history.query = typed
                await history.search?.value
                new.append(TakeSearchBenchmark.now() - start)
                #expect(history.found == Array(rows.prefix(200)))
            }
            Self.say(count, "'\(typed)' whole scan and rows", "key to answer", old)
            Self.say(count, "'\(typed)' this branch", "key to answer", new)
        }

        var whole: [Double] = []
        var quiet = Self.plans.map { _ in [Double]() }
        for round in 0..<rounds {
            let start = TakeSearchBenchmark.now()
            _ = try await store.onQueue {
                try TakeSearchBenchmark.wholeScan($0, "quzzt", limit: 201, before: before)
            }
            whole.append(TakeSearchBenchmark.now() - start)
            for step in Self.plans.indices {
                let index = (step + round) % Self.plans.count
                let start = TakeSearchBenchmark.now()
                _ = try await Self.search(store, "quzzt", before: before, Self.plans[index])
                quiet[index].append(TakeSearchBenchmark.now() - start)
            }
        }
        Self.say(count, "one whole scan", "answer", whole)
        for (index, plan) in Self.plans.enumerated() {
            Self.say(count, plan.name, "answer", quiet[index])
            let stop = TakeSearchBenchmark.Stop()
            let busy = Self.searches(store, before: before, plan, until: stop)
            usleep(20_000)
            var reads: [Double] = []
            for _ in 0..<400 {
                let start = TakeSearchBenchmark.now()
                _ = try store.take(id: ids[0])
                reads.append(TakeSearchBenchmark.now() - start)
                usleep(1500)
            }
            var saves: [Double] = []
            for _ in 0..<150 {
                let take = Kit.take(at: AppClock.now, index: 3)
                let start = TakeSearchBenchmark.now()
                try store.save(take, audio: nil)
                saves.append(TakeSearchBenchmark.now() - start)
                usleep(1500)
            }
            stop.asked.withLock { $0 = true }
            Self.say(count, plan.name, "answer under load", await busy.value)
            Self.say(count, plan.name, "main read behind", reads)
            Self.say(count, plan.name, "main save behind", saves)
        }

        for searching in [false, true] {
            let stop = TakeSearchBenchmark.Stop()
            let busy =
                searching
                ? Self.searches(store, before: before, Self.plans[0], until: stop) : nil
            var times: [Double] = []
            for _ in 0..<(count > 50_000 ? 9 : 25) {
                try Self.leave(200, in: store)
                let start = TakeSearchBenchmark.now()
                let removed = await store.startHousekeeping().value
                times.append(TakeSearchBenchmark.now() - start)
                #expect(removed == 200)
            }
            stop.asked.withLock { $0 = true }
            Self.say(count, "housekeeping", searching ? "behind searches" : "alone", times)
            if let busy {
                Self.say(count, "housekeeping", "search answer during it", await busy.value)
            }
        }
        try store.close()
    }

    static func searches(
        _ store: TakeStore, before: Date, _ plan: Plan, until stop: TakeSearchBenchmark.Stop
    ) -> Task<[Double], Never> {
        Task { @concurrent in
            var answers: [Double] = []
            while !stop.asked.withLock({ $0 }) {
                let start = TakeSearchBenchmark.now()
                _ = try? await Self.search(store, "quzzt", before: before, plan)
                answers.append(TakeSearchBenchmark.now() - start)
            }
            return answers
        }
    }

    static func leave(_ count: Int, in store: TakeStore) throws {
        for _ in 0..<count {
            try Data([1]).write(
                to: store.directory.appending(path: TakeStore.audioPath(for: UUID())))
        }
    }

    static func say(_ count: Int, _ plan: String, _ what: String, _ times: [Double]) {
        let sorted = times.sorted()
        guard let worst = sorted.last else { return }
        print(
            "BENCH slices|\(count)|\(plan)|\(what)|"
                + String(
                    format: "%.2f|%.2f|%.2f", sorted[sorted.count / 2],
                    sorted[sorted.count * 95 / 100], worst) + "|n=\(sorted.count)")
    }
}
