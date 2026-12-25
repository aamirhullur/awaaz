import Foundation
import Synchronization
import Testing

// ADR 0013 D421
@Suite nonisolated struct ScanTurnsTests {
    nonisolated struct Function {
        let file: String
        let type: String
        let name: String
        let headers: [String]
        let body: String
        var key: String { type + "." + name }
        var isTest: Bool { headers[0].contains(SourceScan.regex(#"@Test\b"#)) }
    }

    static var walk: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\bSourceScan\s*\.\s*(files|testFiles|count)\b|\bCommentRule\s*\.\s*scan\b|\b(enumerator|contentsOfDirectory|subpathsOfDirectory|subpaths)\s*\(\s*(at|atPath)\s*:\s*(SourceScan\s*\.\s*)?(root|sources|tests)\b"#
        )
    }
    static var function: Regex<AnyRegexOutput> { SourceScan.regex(#"\bfunc\s+(\w+)"#) }
    static var type: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b(struct|class|enum|actor|extension)\s+(\w+)"#)
    }
    static var call: Regex<AnyRegexOutput> {
        SourceScan.regex(#"(?:\b(Self|[A-Z]\w*)\s*\.\s*)?\b(\w+)\s*\("#)
    }
    static var scanTest: Regex<AnyRegexOutput> { SourceScan.regex(#"@Test\b[\s\S]*\.scan\b"#) }
    static var scanSuite: Regex<AnyRegexOutput> { SourceScan.regex(#"@Suite\b[\s\S]*\.scan\b"#) }

    // ADR 0013 D421
    static func functions(in text: String, file: String) -> [Function] {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        let stops: Set<UInt8> = [UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: ";")]
        return code.matches(of: Self.function).compactMap { match in
            let offset = code.utf8.distance(from: code.startIndex, to: match.range.lowerBound)
            var start = offset
            while start > 0, !stops.contains(bytes[start - 1]) { start -= 1 }
            var open = code.utf8.distance(from: code.startIndex, to: match.range.upperBound)
            var depth = 0
            while open < bytes.count {
                let byte = bytes[open]
                if byte == UInt8(ascii: "(") || byte == UInt8(ascii: "[") { depth += 1 }
                if byte == UInt8(ascii: ")") || byte == UInt8(ascii: "]") { depth -= 1 }
                if depth == 0, byte == UInt8(ascii: "{") || byte == UInt8(ascii: "}") { break }
                open += 1
            }
            guard open < bytes.count, bytes[open] == UInt8(ascii: "{") else { return nil }
            var close = open + 1
            var braces = 1
            while close < bytes.count, braces > 0 {
                if bytes[close] == UInt8(ascii: "{") { braces += 1 }
                if bytes[close] == UInt8(ascii: "}") { braces -= 1 }
                close += 1
            }
            let own = Self.own(
                String(decoding: bytes[start..<open], as: UTF8.self))
            let enclosing = SourceScan.headers(around: offset, in: code).map(
                Self.own)
            let owner = enclosing.lazy.compactMap { $0.firstMatch(of: Self.type) }.first
            return Function(
                file: file, type: owner.flatMap { $0.output[2].substring.map(String.init) } ?? "",
                name: String(match.output[1].substring ?? ""), headers: [own] + enclosing,
                body: String(decoding: bytes[open..<close], as: UTF8.self))
        }
    }

    static func own(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        var first = lines.lastIndex { !$0.isEmpty } ?? 0
        while first > 0, lines[first - 1].hasPrefix("@") { first -= 1 }
        return lines[first...].joined(separator: " ")
    }

    static func runsOnTheMainActor(_ declarations: [String]) -> Bool {
        for declaration in declarations {
            if declaration.contains(
                SourceScan.regex(#"\bnonisolated\b|@concurrent\b|\bactor\s+\w"#))
            {
                return false
            }
            if declaration.contains(SourceScan.regex(#"@MainActor\b"#)) { return true }
        }
        return true
    }

    static func callees(of function: Function) -> Set<String> {
        Set(
            function.body.matches(of: Self.call).map { match in
                let qualifier = match.output[1].substring.map(String.init)
                let owner = qualifier == nil || qualifier == "Self" ? function.type : qualifier!
                return owner + "." + String(match.output[2].substring ?? "")
            })
    }

    // ADR 0013 D421
    static func unturned(in files: [String: String]) -> [String] {
        let all = files.flatMap { Self.functions(in: $0.value, file: $0.key) }
        var walking = Set(all.filter { $0.body.contains(Self.walk) }.map(\.key))
        var grew = true
        while grew {
            grew = false
            for function in all where !walking.contains(function.key) {
                if !Self.callees(of: function).isDisjoint(with: walking) {
                    walking.insert(function.key)
                    grew = true
                }
            }
        }
        return all.filter(\.isTest).compactMap { test in
            let marked =
                test.headers[0].contains(Self.scanTest)
                || test.headers.dropFirst().contains { $0.contains(Self.scanSuite) }
            let turns = marked || test.body.contains("ScanTurns.shared.run")
            if walking.contains(test.key), !turns {
                return
                    "\(test.file): \(test.name) walks the source tree but takes no turn; mark it or its suite .scan, so it cannot hold a thread of the shared pool for a minute under load while every timed test waits (ADR 0013 D421)"
            }
            if marked, Self.runsOnTheMainActor(test.headers) {
                return
                    "\(test.file): \(test.name) takes a turn but runs on the main actor, so its walk still blocks every main-actor test; move it to a nonisolated suite (ADR 0013 D421)"
            }
            return nil
        }.sorted()
    }

    @Test(.scan) func everyTestThatWalksTheTreeTakesATurnOffTheMainActor() throws {
        var files: [String: String] = [:]
        for file in SourceScan.testFiles(under: "AwaazTests") {
            files[file] = try SourceScan.testText(of: file)
        }
        for message in Self.unturned(in: files) { Issue.record(Comment(rawValue: message)) }
    }

    @Test func aTestThatWalksIsFoundByTestAndThroughItsHelpers() {
        let marked = """
            @Suite(.scan) nonisolated struct Marked {
                @Test func a() { _ = SourceScan.files() }
            }
            """
        let mixed = """
            @Suite nonisolated struct Mixed {
                static func found() -> [String] { SourceScan.testFiles() }
                @Test(.scan) func marked() { _ = Self.found() }
                @Test func unmarked() { _ = found() }
                @Test func ownFolder() { _ = FileManager.default.enumerator(at: folder) }
                @Test func said() { let text = "@Test(.scan) SourceScan.files()" }
            }
            """
        let other = """
            nonisolated struct Other {
                @Test func viaAnother() throws { _ = try Mixed.found() }
                @Test func byPath() throws {
                    _ = try FileManager.default.contentsOfDirectory(
                        atPath: SourceScan.root.path())
                }
                @Test func itself() async throws {
                    try await ScanTurns.shared.run { _ = Mixed.found() }
                }
            }
            """
        let main = """
            @MainActor @Suite struct OnMain {
                @Test(.scan) func walks() { _ = SourceScan.count(x) }
            }
            enum Helper {
                static func all() -> [String] { SourceScan.files() }
            }
            """
        let found = Self.unturned(in: [
            "M.swift": marked, "X.swift": mixed, "O.swift": other, "H.swift": main,
        ])
        #expect(found.count == 4, "\(found)")
        #expect(found.contains { $0.hasPrefix("X.swift: unmarked walks") })
        #expect(found.contains { $0.hasPrefix("O.swift: viaAnother walks") })
        #expect(found.contains { $0.hasPrefix("O.swift: byPath walks") })
        #expect(
            found.contains {
                $0.hasPrefix("H.swift: walks takes a turn but runs on the main actor")
            })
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

    // ADR 0013 D421
    @Test(.timeLimit(.minutes(1))) func aTurnTakenInsideATurnGoesStraightThrough() async throws {
        let turns = ScanTurns(width: 1)
        let inner = try await turns.run { try await turns.run { turns.running } }
        #expect(inner == 1)
        #expect(turns.running == 0)
        let other = ScanTurns(width: 1)
        let both = try await turns.run { try await other.run { turns.running + other.running } }
        #expect(both == 2, "a turn of one ScanTurns does not pass for another")
    }

    @concurrent static func one() async -> Int { 1 }

    // ADR 0013 D421
    @Test(.timeLimit(.minutes(1))) func aWaiterHoldsNoThreadOfThePool() async throws {
        let turns = ScanTurns(width: 1)
        let waiters = ProcessInfo.processInfo.activeProcessorCount * 4
        let (release, done) = AsyncStream.makeStream(of: Void.self)
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await turns.run { for await _ in release {} } }
            while turns.running == 0 { await Task.yield() }
            for _ in 0..<waiters { group.addTask { try await turns.run {} } }
            while turns.waiting < waiters { await Task.yield() }
            #expect(await Self.one() == 1, "the pool still runs work while \(waiters) wait")
            done.finish()
            try await group.waitForAll()
        }
        #expect(turns.running == 0 && turns.waiting == 0)
    }

    @Test func theSharedTurnsLeaveOneCoreFree() {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        #expect(ScanTurns.shared.width == max(1, cores - 1))
    }
}
