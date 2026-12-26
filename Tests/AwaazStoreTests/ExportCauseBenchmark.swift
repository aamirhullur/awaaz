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

    nonisolated static func politely(_ body: () throws -> Void) rethrows {
        let before = getiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD, IOPOL_UTILITY)
        defer { setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD, before) }
        try body()
    }

    static func parts(_ count: Int, _ store: TakeStore, in folder: URL) throws {
        let ids = try store.takeIDs()
        var times: [String: [Duration]] = [:]
        func time(_ name: String, _ body: () throws -> Void) rethrows {
            times[name, default: []].append(
                try Kit.clock.measure { try autoreleasepool(invoking: body) })
        }
        func hundreds(_ body: ([UUID]) throws -> Void) rethrows {
            for start in stride(from: 0, to: ids.count, by: 100) {
                try autoreleasepool {
                    try body(Array(ids[start..<min(start + 100, ids.count)]))
                }
            }
        }
        for _ in 0..<3 {
            try time("read each from the live store") {
                for id in ids { try autoreleasepool { _ = try store.take(id: id) } }
            }
            let moment = try store.moment()
            try time("read each from a fresh clone") {
                for id in ids { try autoreleasepool { _ = try moment.take(id: id) } }
            }
            try time("read each from the same clone again") {
                for id in ids { try autoreleasepool { _ = try moment.take(id: id) } }
            }
            let other = try store.moment()
            try time("read hundreds from a fresh clone") {
                try hundreds { _ = try other.takes(ids: $0) }
            }
            try time("ask the live store in hundreds") {
                try hundreds { _ = try store.missingTakes(in: $0) }
            }
            var records: [TakeRecord] = []
            try hundreds { records += try moment.takes(ids: $0) }
            let one = folder.appending(path: "parts.json")
            for size in [1, 100] {
                var pieces: [Data] = []
                try time("encode by \(size)") {
                    let encoder = Exporter.encoder
                    for start in stride(from: 0, to: records.count, by: size) {
                        try autoreleasepool {
                            pieces.append(
                                try encoder.encode(
                                    Array(records[start..<min(start + size, records.count)])))
                        }
                    }
                }
                try time("write by \(size)") {
                    try Data().write(to: one)
                    let file = try FileHandle(forWritingTo: one)
                    for piece in pieces { try file.write(contentsOf: piece) }
                    try file.close()
                }
            }
            var whole = Data()
            try time("encode whole") { whole = try Exporter.encoder.encode(records) }
            try time("write whole, atomic") { try whole.write(to: one, options: .atomic) }
        }
        for (name, all) in times.sorted(by: { $0.key < $1.key }) {
            Kit.say("\(count) takes PART \(name): \(all.map(Kit.ms).joined(separator: ", "))")
        }
    }

    static func rounds(_ tag: String, _ count: Int, _ store: TakeStore, in folder: URL) throws {
        let old: @Sendable (URL) throws -> Void = {
            _ = try OldExport(store: store).exportAll(to: $0)
        }
        let new: @Sendable (URL) throws -> Void = {
            _ = try Exporter(store: store).exportAll(to: $0)
        }
        let polite: @Sendable (URL) throws -> Void = { url in
            try politely { _ = try Exporter(store: store).exportAll(to: url) }
        }
        let order: [[(String, @Sendable (URL) throws -> Void)]] = [
            [("OLD", old), ("NEW", new), ("POLITE", polite)],
            [("NEW", new), ("POLITE", polite), ("OLD", old)],
            [("POLITE", polite), ("OLD", old), ("NEW", new)],
            [("NEW", new), ("OLD", old), ("POLITE", polite)],
        ]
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
        for round in order.dropLast() {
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

    @Test(arguments: [30_000, 100_000]) func takes(count: Int) throws {
        try Kit.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            try Kit.seedTakes(count, in: store)
            if count == 30_000 { try Self.parts(count, store, in: folder) }
            try Self.rounds("\(count) takes", count, store, in: folder)
        }
    }
}
