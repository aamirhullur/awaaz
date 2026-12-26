import AwaazCore
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0013 D298
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct StoredTakeBenchmark {
    static let clock = ContinuousClock()

    static func record(_ index: Int, at start: Date) -> TakeRecord {
        let words = ["the", "plan", "is", "to", "move", "this", "over", "and", "then", "look"]
        let text = (0..<40).map { words[($0 * $0 + index) % words.count] }.joined(separator: " ")
        return TakeRecord(
            startedAt: start, durationMs: 15_000, rawText: text, finalText: text, mode: .dictate,
            appBundleID: "com.example.editor", appName: "Editor",
            receipt: Receipt(
                appName: "Editor", bundleID: "com.example.editor", text: text, insertedAt: start),
            levels: Array(repeating: 9, count: 180))
    }

    static func threadTime() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) * 1e3 + Double(time.tv_nsec) / 1e6
    }

    static func timed(_ body: () -> Void) -> (wall: Double, cpu: Double) {
        let cpu = threadTime()
        let took = clock.measure(body).components
        return (
            Double(took.seconds) * 1e3 + Double(took.attoseconds) / 1e15, threadTime() - cpu
        )
    }

    static func shown(_ times: [Double]) -> String {
        let sorted = times.sorted()
        return String(
            format: "median %.1f worst %.1f", sorted[sorted.count / 2], sorted[sorted.count - 1])
    }

    @Test func aStoredTakeAfterGoingBack() throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-stored-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let now = AppClock.now
        try store.queue.write { db in
            for index in 0..<40_200 {
                try TakeRow(
                    Self.record(index, at: now.addingTimeInterval(-Double(index) * 864)),
                    createdAt: now
                ).insert(db)
            }
        }
        var next = 1.0
        for deep in [180, 3_200, 12_800, 40_000] {
            let model = HistoryModel(center: NotificationCenter())
            model.store = store
            model.show(day: now.addingTimeInterval(-Double(deep) * 864), scroll: true)
            for condition in ["one", "same start", "two at once", "busy machine"] {
                let stop = Mutex(false)
                if condition == "busy machine" {
                    for _ in 0..<ProcessInfo.processInfo.activeProcessorCount * 2 {
                        Thread.detachNewThread {
                            var value = 1.0
                            while !stop.withLock({ $0 }) {
                                for step in 1...10_000 {
                                    value = (value + Double(step)).squareRoot()
                                }
                            }
                        }
                    }
                }
                for before in [true, false] {
                    var wall: [Double] = []
                    var cpu: [Double] = []
                    for round in 0..<(before ? 7 : 25) {
                        let takes = condition == "two at once" ? 2 : 1
                        for _ in 0..<takes {
                            if condition != "same start" || round == 0 { next += 1 }
                            try store.save(
                                Self.record(Int(next), at: now.addingTimeInterval(next)),
                                audioData: nil)
                        }
                        let took = Self.timed {
                            for _ in 0..<takes {
                                if before { model.reload() } else { model.reloadAfterTake() }
                            }
                        }
                        wall.append(took.wall)
                        cpu.append(took.cpu)
                    }
                    let rows = model.rows
                    let sections = model.sections
                    model.reload()
                    #expect(rows == model.rows)
                    #expect(sections == model.sections)
                    print(
                        "BENCH stored take, \(condition), \(rows.count) rows, \(before ? "before" : "after") | wall \(Self.shown(wall)) ms | cpu \(Self.shown(cpu)) ms"
                    )
                }
                stop.withLock { $0 = true }
            }
            let stats = Self.timed { for _ in 0..<10 { _ = model.stats } }
            let chips = Self.timed { for _ in 0..<10 { _ = model.chips } }
            let today = Self.timed {
                for _ in 0..<10 { _ = TodaySummary(rows: model.rows, now: now) }
            }
            print(
                "BENCH header parts, \(model.rows.count) rows | stats \(stats.wall / 10) ms | chips \(chips.wall / 10) ms | TodaySummary \(today.wall / 10) ms"
            )
        }
    }
}
