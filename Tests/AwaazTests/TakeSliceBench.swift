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

    nonisolated enum Gap: Sendable {
        case none, whenWaited
        case block(UInt32)
    }

    nonisolated struct Plan: Sendable {
        var name: String
        var first: Int
        var most: Int
        var gap: Gap
        var hops: Bool
        var target: Double?
    }

    nonisolated static let plans: [Plan] = {
        var plans: [Plan] = []
        for size in [500, 1000, 2000, 4000] {
            plans.append(
                Plan(name: "\(size) hop none", first: size, most: size, gap: .none, hops: true))
        }
        for size in [500, 1000, 2000] {
            for gap in [20, 50, 100, 200] as [UInt32] {
                plans.append(
                    Plan(
                        name: "\(size) hop usleep\(gap)", first: size, most: size, gap: .block(gap),
                        hops: true))
            }
        }
        plans.append(
            Plan(name: "500 hop waiter", first: 500, most: 500, gap: .whenWaited, hops: true))
        plans.append(
            Plan(name: "1000 hop waiter", first: 1000, most: 1000, gap: .whenWaited, hops: true))
        plans.append(
            Plan(
                name: "500 one thread usleep50", first: 500, most: 500, gap: .block(50), hops: false
            ))
        plans.append(
            Plan(
                name: "1000 one thread usleep50", first: 1000, most: 1000, gap: .block(50),
                hops: false))
        plans.append(
            Plan(
                name: "500 to 4000 hop usleep50", first: 500, most: 4000, gap: .block(50),
                hops: true))
        plans.append(
            Plan(
                name: "500 to 5 ms hop usleep50", first: 500, most: 16000, gap: .block(50),
                hops: true, target: 5))
        return plans
    }()

    nonisolated static func slice(
        _ store: TakeStore, _ query: String, limit: Int, before: Double, size: Int,
        holds: Holds
    ) throws -> (takes: [TakeRecord], start: Double?) {
        try store.queue.read { db in
            let began = TakeSearchBenchmark.now()
            defer { holds.add(TakeSearchBenchmark.now() - began) }
            let start = try Double.fetchOne(
                db,
                sql: """
                    SELECT startedAt FROM takes WHERE startedAt < ?
                    ORDER BY startedAt DESC LIMIT 1 OFFSET ?
                    """, arguments: [before, size - 1])
            let like = TakeStore.likePattern(query)
            var request = TakeRow.listed.filter(
                sql: """
                    startedAt < ? AND (finalText LIKE ? ESCAPE '\\' OR rawText LIKE ? ESCAPE '\\'
                    OR appName LIKE ? ESCAPE '\\')
                    """, arguments: [before, like, like, like]
            ).order(sql: "startedAt DESC, createdAt DESC")
            if let start { request = request.filter(sql: "startedAt >= ?", arguments: [start]) }
            return (try request.limit(limit).fetchAll(db).map { try $0.record() }, start)
        }
    }

    @concurrent nonisolated static func search(
        _ store: TakeStore, _ query: String, limit: Int, before: Date, _ plan: Plan,
        holds: Holds
    ) async throws -> [TakeRecord] {
        var found: [TakeRecord] = []
        var end: Double? = before.timeIntervalSinceReferenceDate
        var size = plan.first
        if !plan.hops {
            return try await store.onQueue { store in
                var found: [TakeRecord] = []
                var end: Double? = before.timeIntervalSinceReferenceDate
                while let before = end, found.count < limit {
                    let next = try slice(
                        store, query, limit: limit - found.count, before: before, size: plan.first,
                        holds: holds)
                    found += next.takes
                    end = next.start
                    if case .block(let gap) = plan.gap { usleep(gap) }
                }
                return found
            }
        }
        while let before = end, found.count < limit {
            let left = limit - found.count
            let now = size
            let (next, took) = try await store.onQueue { store in
                let began = TakeSearchBenchmark.now()
                let next = try slice(
                    store, query, limit: left, before: before, size: now, holds: holds)
                let took = TakeSearchBenchmark.now() - began
                if case .block(let gap) = plan.gap { usleep(gap) }
                return (next, took)
            }
            found += next.takes
            end = next.start
            if let target = plan.target {
                size = min(plan.most, max(plan.first, Int(Double(size) * min(2, target / took))))
            } else {
                size = min(plan.most, size * 2)
            }
            if case .whenWaited = plan.gap, store.queue.hasWaiter {
                try await Task.sleep(for: .microseconds(500))
            }
        }
        return found
    }

    @Test(arguments: [20_000, 100_000]) func slices(count: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(
            directory: folder, custody: InMemoryKeyCustody(), sweepsAudio: false)
        let ids = try Kit.seedTakes(count, into: store, now: AppClock.now)
        let before = AppClock.now
        let rounds = count > 50_000 ? 5 : 15
        let expected = try TakeSearchBenchmark.wholeScan(
            store, "rare 77", limit: 201, before: before)

        var whole: [Double] = []
        var quiet = Self.plans.map { _ in [Double]() }
        let holds = Self.plans.map { _ in Holds() }
        for round in 0..<rounds {
            let start = TakeSearchBenchmark.now()
            _ = try await store.onQueue {
                try TakeSearchBenchmark.wholeScan($0, "quzzt", limit: 201, before: before)
            }
            whole.append(TakeSearchBenchmark.now() - start)
            for step in Self.plans.indices {
                let index = (step + round * 7) % Self.plans.count
                let start = TakeSearchBenchmark.now()
                _ = try await Self.search(
                    store, "quzzt", limit: 201, before: before, Self.plans[index],
                    holds: holds[index])
                quiet[index].append(TakeSearchBenchmark.now() - start)
            }
        }
        Self.say(count, "one whole scan", "answer", whole)
        for (index, plan) in Self.plans.enumerated() {
            let same = try await Self.search(
                store, "rare 77", limit: 201, before: before, plan, holds: Holds())
            #expect(same == expected)
            Self.say(count, plan.name, "answer", quiet[index])
            Self.say(count, plan.name, "hold", holds[index].times.withLock { $0 })

            let stop = TakeSearchBenchmark.Stop()
            let busy = Task { @concurrent in
                var answers: [Double] = []
                while !stop.asked.withLock({ $0 }) {
                    let start = TakeSearchBenchmark.now()
                    _ = try? await Self.search(
                        store, "quzzt", limit: 201, before: before, plan, holds: Holds())
                    answers.append(TakeSearchBenchmark.now() - start)
                }
                return answers
            }
            usleep(20_000)
            var reads: [Double] = []
            for _ in 0..<150 {
                let start = TakeSearchBenchmark.now()
                _ = try store.take(id: ids[0])
                reads.append(TakeSearchBenchmark.now() - start)
                usleep(1500)
            }
            var saves: [Double] = []
            for _ in 0..<60 {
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
        for asked in [20, 50, 100, 200] as [UInt32] {
            let slept = try await store.onQueue { _ in
                (0..<200).map { _ in
                    let start = TakeSearchBenchmark.now()
                    usleep(asked)
                    return TakeSearchBenchmark.now() - start
                }
            }
            Self.say(count, "usleep \(asked)", "lasts", slept)
        }
        try store.close()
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

    nonisolated final class Holds: Sendable {
        let times = Mutex<[Double]>([])
        func add(_ time: Double) { times.withLock { $0.append(time) } }
    }
}
