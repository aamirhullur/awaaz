import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct ExportCauseBenchmark {
    typealias Kit = ExportBenchmark

    static func summary(_ all: [Duration]) -> String {
        let sorted = all.sorted()
        guard let last = sorted.last else { return "none" }
        let slow = sorted.count { $0 > .milliseconds(30) }
        return
            "median \(Kit.ms(sorted[sorted.count / 2])) p99 \(Kit.ms(sorted[sorted.count * 99 / 100])) worst \(Kit.ms(last)) over30ms \(slow) of \(sorted.count)"
    }

    static func parts(_ count: Int, _ store: TakeStore) throws {
        let ids = try store.takeIDs()
        var each: [Duration] = []
        var once: [Duration] = []
        for _ in 0..<5 {
            each.append(
                try Kit.clock.measure {
                    for start in stride(from: 0, to: ids.count, by: 100) {
                        let some = ids[start..<min(start + 100, ids.count)]
                        _ = try store.queue.read { db in
                            try some.filter { try !TakeRow.exists(db, key: $0.uuidString) }
                        }
                    }
                })
            once.append(
                try Kit.clock.measure {
                    for start in stride(from: 0, to: ids.count, by: 100) {
                        _ = try store.missingTakes(
                            in: Array(ids[start..<min(start + 100, ids.count)]))
                    }
                })
        }
        Kit.say(
            "\(count) takes PART ask the live store: one by one \(each.map(Kit.ms).joined(separator: ", ")); one query for each hundred \(once.map(Kit.ms).joined(separator: ", "))"
        )
    }

    static func rounds(_ tag: String, _ count: Int, _ store: TakeStore, in folder: URL) throws {
        let old: @Sendable (URL) throws -> Void = {
            _ = try OldExport(store: store).exportAll(to: $0)
        }
        let new: @Sendable (URL) throws -> Void = {
            _ = try Exporter(store: store).exportAll(to: $0)
        }
        typealias Run = (String, @Sendable (URL) throws -> Void)
        let order: [[Run]] = (0..<(count > 30_000 ? 4 : 8)).map {
            $0.isMultiple(of: 2) ? [("OLD", old), ("NEW", new)] : [("NEW", new), ("OLD", old)]
        }
        var times: [String: [Duration]] = [:]
        for round in order {
            for (name, export) in round {
                let out = folder.appending(path: "timed")
                times[name, default: []].append(
                    Kit.clock.measure { autoreleasepool { try? export(out) } })
                try FileManager.default.removeItem(at: out)
            }
        }
        for (name, all) in times.sorted(by: { $0.key < $1.key }) {
            Kit.say("\(tag) TIME \(name): \(all.map(Kit.ms).joined(separator: ", "))")
        }
        let idle: @Sendable (URL) throws -> Void = { _ in
            usleep(12_000_000)
        }
        var saves: [String: [Duration]] = [:]
        var reads: [String: [Duration]] = [:]
        for round in order.prefix(count > 30_000 ? 2 : 4) {
            for (name, export) in [("IDLE", idle)] + round {
                let out = folder.appending(path: "waited")
                let (read, save) = try Kit.waits(store) { try export(out) }
                reads[name, default: []] += read
                saves[name, default: []] += save
                if name != "IDLE" { try FileManager.default.removeItem(at: out) }
            }
        }
        for name in saves.keys.sorted() {
            Kit.say(
                "\(tag) WAITS \(name): read \(summary(reads[name] ?? [])); save \(summary(saves[name] ?? []))"
            )
        }
    }

    @Test(arguments: [5_000, 30_000, 100_000]) func takes(count: Int) throws {
        try Kit.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            try Kit.seedTakes(count, in: store)
            try Self.parts(count, store)
            try Self.rounds("\(count) takes", count, store, in: folder)
        }
    }
}
