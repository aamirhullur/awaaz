import AwaazCore
import Darwin
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D125
@Suite struct SelectionKilledTests {
    typealias Contents = [String: [[DatabaseValue]]]

    enum Step: String, CaseIterable, Codable, Sendable {
        case deleting, restoring
    }

    static let kills = 8
    static let finished: Int32 = 3
    static let chosen = 20..<140
    static let ids = (0..<160).map { index in
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index))!
    }

    static func open(_ folder: URL, _ key: DataKey) throws -> TakeStore {
        try TakeStore(directory: folder, custody: InMemoryKeyCustody(key: key))
    }

    static func take(_ index: Int) -> TakeRecord {
        TakeStoreTests.record(
            id: ids[index],
            startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000 + Double(index)))
    }

    static func audio(_ index: Int) -> Data { Data("m4a \(index)".utf8) }

    static func outcome(_ index: Int) -> FixOutcome {
        FixOutcome(
            takeID: ids[index], kind: .learned, pasted: "plim", typed: "Plym",
            at: Date(timeIntervalSinceReferenceDate: 780_000_000 + Double(index)))
    }

    static func fix(_ index: Int) -> PendingFix {
        PendingFix(
            heard: "plim", written: "Plym", takeID: ids[index],
            at: Date(timeIntervalSinceReferenceDate: 780_000_000 + Double(index)))
    }

    static func run(_ step: Step, on store: TakeStore) throws {
        switch step {
        case .deleting: _ = try store.delete(ids: chosen.map { ids[$0] })
        case .restoring:
            try store.restore(
                chosen.map { (take($0), audio($0)) }, outcomes: chosen.map(outcome),
                pendingFixes: chosen.map(fix))
        }
    }

    static func check(_ store: TakeStore, hasChosen: Bool) throws {
        let check = try store.queue.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") }
        #expect(check == "ok")
        let there = ids.indices.filter { !chosen.contains($0) || hasChosen }
        #expect(try store.takes(limit: 200).map(\.id) == there.reversed().map { ids[$0] })
        for index in there {
            #expect(try store.audio(for: ids[index]) == audio(index))
        }
        #expect(try store.fixOutcomes(takes: ids) == there.map(outcome))
        #expect(try store.pendingFixes() == there.map(fix))
        #expect(try store.sealedAudioFiles().count == there.count)
    }

    @Test(arguments: Step.allCases)
    func aProcessKilledAtAnyMomentLeavesAllOfTheSelectionOrNone(step: Step) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-selection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = DataKey.random()
        let start = directory.appending(path: "start")
        let store = try Self.open(start, key)
        try store.restore(
            Self.ids.indices.map { (Self.take($0), Self.audio($0)) },
            outcomes: Self.ids.indices.map(Self.outcome),
            pendingFixes: Self.ids.indices.map(Self.fix))
        try Self.check(store, hasChosen: true)
        if step == .restoring {
            try Self.run(.deleting, on: store)
            try Self.check(store, hasChosen: false)
        }
        try store.close()
        let done = directory.appending(path: "done")
        try FileManager.default.copyItem(at: start, to: done)
        let whole = try Self.open(done, key)
        let began = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        try Self.run(step, on: whole)
        let took = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - began

        var killed = 0
        var gone = 0
        for round in 0..<Self.kills {
            let folder = directory.appending(path: "\(round)")
            try FileManager.default.copyItem(at: start, to: folder)
            defer { try? FileManager.default.removeItem(at: folder) }
            let result = try await #require(processExitsWith: .failure) {
                [
                    step = step as Step, path = folder.path(percentEncoded: false) as String,
                    key = key.data as Data,
                    delay = UInt64.random(in: 0...(took * 3 / 2)) as UInt64
                ] in
                let store = try SelectionKilledTests.open(
                    URL(filePath: path, directoryHint: .isDirectory), try DataKey(data: key))
                let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + delay
                Thread.detachNewThread {
                    while clock_gettime_nsec_np(CLOCK_UPTIME_RAW) < end {}
                    raise(SIGKILL)
                }
                try SelectionKilledTests.run(step, on: store)
                _exit(SelectionKilledTests.finished)
            }
            switch result.exitStatus {
            case ExitStatus.signal(SIGKILL): killed += 1
            case .exitCode(Self.finished): break
            default: Issue.record("the child ended with \(result.exitStatus)")
            }
            let left = try Self.open(folder, key)
            try left.removeUnclaimedAudio()
            let isThere = try left.take(id: Self.ids[Self.chosen.lowerBound]) != nil
            if !isThere { gone += 1 }
            try Self.check(left, hasChosen: isThere)
        }
        print("BENCH killed while \(step): \(killed) of \(Self.kills), selection gone \(gone)")
    }
}
