import AwaazCore
import AwaazStore
import Foundation
import Observation
import Testing

@testable import Awaaz
@testable import AwaazStore

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
@MainActor struct HousekeepingScheduleBenchmark {
    typealias Base = StartupStoreBenchmark

    nonisolated enum Arm: String, CaseIterable {
        case none, atOnce, quiet
    }

    nonisolated enum Walk: String, CaseIterable {
        case none, plain, pausing
    }

    @Observable final class Use {
        var takes = false
    }

    @Test func launches() async throws { try await onAVolume(timeLaunches) }

    @Test func walks() async throws { try await onAVolume(timeWalks) }

    private func onAVolume(
        _ measure: (Int, BenchVolume, URL, InMemoryKeyCustody) async throws -> Void
    ) async throws {
        let takes = Int(ProcessInfo.processInfo.environment["AWAAZ_BENCH_TAKES"] ?? "") ?? 40_000
        let volume = try await BenchVolume()
        do {
            let directory = volume.mount.appending(path: "store")
            let custody = InMemoryKeyCustody(key: DataKey.random())
            try Base.seed(takes, in: directory, custody: custody)
            try await measure(takes, volume, directory, custody)
            #expect(try Base.count(directory) == takes)
        } catch {
            await volume.remove()
            throw error
        }
        await volume.remove()
    }

    private func timeLaunches(
        _ takes: Int, _ volume: BenchVolume, _ directory: URL, _ custody: InMemoryKeyCustody
    ) async throws {
        StoreTrace.trial = .pausing
        for round in 0..<10 {
            for moments in [[1.0, 10, 60], [33.0]] {
                for arm in Arm.allCases.shuffled() {
                    try await volume.goCold()
                    try await launch(arm, takes, directory, custody, round: round, moments)
                }
            }
        }
    }

    private func timeWalks(
        _ takes: Int, _ volume: BenchVolume, _ directory: URL, _ custody: InMemoryKeyCustody
    ) async throws {
        var length = Duration.seconds(8)
        for round in 0..<(takes > 40_000 ? 14 : 20) {
            for walk in Walk.allCases.shuffled() {
                try await volume.goCold()
                StoreTrace.trial = walk == .plain ? .plain : .pausing
                let store = try TakeStore(directory: directory, custody: custody)
                let wait = length
                let idle = walk == .none
                let probe = try await Base.probe(store) {
                    if idle {
                        try? await Task.sleep(for: wait)
                    } else {
                        _ = await store.startHousekeeping().value
                    }
                }
                if walk != .none { length = .milliseconds(Int(probe.took)) }
                Base.say(
                    "WALK takes=\(takes) round=\(round) arm=\(walk) took=\(Int(probe.took)) \(Self.text(probe.saves, probe.reads))"
                )
                try store.close()
            }
        }
    }

    private func launch(
        _ arm: Arm, _ takes: Int, _ directory: URL, _ custody: InMemoryKeyCustody, round: Int,
        _ moments: [Double]
    ) async throws {
        let start = Base.clock.now
        let store = try TakeStore(directory: directory, custody: custody)
        let use = Use()
        let housekeeper = Housekeeper()
        housekeeper.takesHold = { use.takes }
        var atOnce: Task<Double, Never>?
        switch arm {
        case .none: break
        case .atOnce:
            atOnce = Task {
                _ = await store.startHousekeeping().value
                return Base.milliseconds(Base.clock.now - start)
            }
        case .quiet: housekeeper.keep(store)
        }
        var ids: [UUID] = []
        for moment in moments {
            try await Task.sleep(until: start + .seconds(moment), clock: .continuous)
            use.takes = true
            let walking = arm == .quiet ? housekeeper.work != nil : atOnce != nil
            try await Task.sleep(for: .seconds(1))
            let (saves, reads, saved) = try await window(store)
            use.takes = false
            ids += saved
            Base.say(
                "LAUNCH takes=\(takes) round=\(round) arm=\(arm) at=\(Int(moment)) started=\(walking) first=\(String(format: "%.1f", saves[0])) \(Self.text(saves, reads))"
            )
        }
        if moments == [33.0], arm == .quiet {
            _ = await housekeeper.work?.value
            Base.say(
                "DONE takes=\(takes) round=\(round) arm=quiet at=\(Int(Base.milliseconds(Base.clock.now - start)))"
            )
        }
        housekeeper.stop()
        await housekeeper.work?.value
        if let at = await atOnce?.value {
            Base.say("DONE takes=\(takes) round=\(round) arm=atOnce at=\(Int(at))")
        }
        for id in ids {
            #expect(try store.audio(for: id).count == 20_000)
            try store.delete(id: id)
        }
        try store.close()
    }

    private func window(_ store: TakeStore) async throws -> ([Double], [Double], [UUID]) {
        let end = Base.clock.now + .milliseconds(1_500)
        let saving = Task.detached {
            var times: [Double] = []
            var ids: [UUID] = []
            repeat {
                let record = TakeRecord(
                    startedAt: .now, durationMs: 900, rawText: "probe", finalText: "Probe.",
                    mode: .dictate, appBundleID: nil, appName: nil)
                times.append(
                    try await Blocking.run(on: .global(qos: .userInitiated)) {
                        try Base.timed { try store.save(record, audioData: Data(count: 20_000)) }
                    })
                ids.append(record.id)
                try await Task.sleep(for: .milliseconds(20))
            } while Base.clock.now < end
            return (times, ids)
        }
        var reads: [Double] = []
        repeat {
            reads.append(try Base.timed { _ = try store.take(id: UUID()) })
            try await Task.sleep(for: .milliseconds(1))
        } while Base.clock.now < end
        let (saves, ids) = try await saving.value
        return (saves, reads, ids)
    }

    static func text(_ saves: [Double], _ reads: [Double]) -> String {
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        let (saves, reads) = (saves.sorted(), reads.sorted())
        return
            "saves=\(saves.count) slow=\(saves.count { $0 > 50 }) savemid=\(number(saves[saves.count / 2])) savemax=\(number(saves[saves.count - 1])) reads=\(reads.count) slowreads=\(reads.count { $0 > 16 }) readmax=\(number(reads[reads.count - 1]))"
    }
}
