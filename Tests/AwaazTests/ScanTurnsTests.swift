import Foundation
import Synchronization
import Testing

// ADR 0013 D421
@Suite nonisolated struct ScanTurnsTests {
    static let walkers = [
        "SourceScan.files(", "SourceScan.testFiles(", "SourceScan.count(", "CommentRule.scan(",
    ]
    static var treeEnumerator: Regex<AnyRegexOutput> {
        SourceScan.regex(#"enumerator\(\s*at:\s*(SourceScan\.)?(sources|tests)\b"#)
    }

    static func walker(in code: String) -> String? {
        if let named = walkers.first(where: { code.contains($0) }) { return named }
        return code.contains(treeEnumerator) ? "FileManager.default.enumerator(at: the tree" : nil
    }
    static let helpers = ["SourceScan.swift", "CommentRule.swift", "ScanTurnsTests.swift"]

    @Test(.scan) func everyTestFileThatReadsTheWholeTreeTakesATurn() throws {
        for file in SourceScan.testFiles(under: "AwaazTests")
        where !Self.helpers.contains(where: { file.hasSuffix("/" + $0) }) {
            let code = SourceScan.code(try SourceScan.testText(of: file))
            guard let walker = Self.walker(in: code) else { continue }
            if !code.contains(".scan)") && !code.contains(".scan,") {
                Issue.record(
                    "\(file) calls \(walker)...) but no test there is marked .scan, so it can hold a thread of the shared pool for a minute under load while every timed test waits (ADR 0013 D421)"
                )
            }
        }
    }

    @Test func aWalkOfTheTreeIsFoundAndAWalkOfATestsOwnFolderIsNot() {
        #expect(Self.walker(in: "for file in SourceScan.files() {}") == "SourceScan.files(")
        #expect(
            Self.walker(in: "FileManager.default.enumerator(\n    at: SourceScan.tests, x: nil)")
                != nil)
        #expect(Self.walker(in: "FileManager.default.enumerator(at: sources, x: nil)") != nil)
        #expect(Self.walker(in: "FileManager.default.enumerator(at: folder, x: nil)") == nil)
    }

    nonisolated final class Most: Sendable {
        let seen = Mutex(0)
    }

    @Test func noMoreThanItsWidthRunAtOnce() async throws {
        let turns = ScanTurns(width: 2)
        let most = Most()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    try await turns.run {
                        let now = turns.running
                        most.seen.withLock { $0 = max($0, now) }
                        for _ in 0..<20 { await Task.yield() }
                    }
                }
            }
            try await group.waitForAll()
        }
        let seen = most.seen.withLock { $0 }
        #expect(seen >= 1 && seen <= 2, "at most 2 at once, saw \(seen)")
        #expect(turns.running == 0)
    }

    @Test func aTurnIsHandedBackWhenTheWorkThrows() async throws {
        let turns = ScanTurns(width: 1)
        await #expect(throws: CancellationError.self) {
            try await turns.run { () throws -> Void in throw CancellationError() }
        }
        #expect(turns.running == 0)
        let after = try await turns.run { "ran" }
        #expect(after == "ran")
    }

    @Test func theSharedTurnsLeaveOneCoreFree() {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        #expect(ScanTurns.shared.width == max(1, cores - 1))
    }
}
