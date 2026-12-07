import Foundation
import Testing

// ADR 0002 D4
@Suite nonisolated struct ModelLoadPriorityTests {
    static var task: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\bTask(\.detached)?\s*(\((?<arguments>[^()]*(\([^()]*\))?[^()]*)\))?\s*\{"#)
    }
    static var loads: Regex<AnyRegexOutput> {
        try! Regex(
            #"\b(warmUp|loadLive|loadWhole|load|compileModel)\s*\(|Prewarm\s*\.\s*run\b|MLModel\s*\("#
        )
    }

    static func lowered(in text: String) -> Int {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        return code.matches(of: task).filter { match in
            let open = code.utf8.distance(from: code.startIndex, to: match.range.upperBound) - 1
            let body = String(
                decoding: bytes[open...IdleFreeTests.closing(bytes, from: open)], as: UTF8.self)
            guard body.contains(loads) else { return false }
            return !code[match.range].contains(SourceScan.regex(#"priority:\s*\.userInitiated\b"#))
        }.count
    }

    @Test func aTaskThatLoadsAModelBelowUserInitiatedIsFound() {
        let code = """
            Task(priority: .userInitiated) { await unified.warmUp() }
            let task = Task {
                _ = try? await streaming?.value
                return try await load(directory)
            }
            Task.detached(priority: .utility) { await Prewarm.run(latency: latency) }
            Task { adopt(try await task.value, from: task) }
            Task(priority: .background) { await engine.cleanup() }
            // Task { await unified.warmUp() }
            """
        #expect(Self.lowered(in: code) == 2)
    }

    @Test func everyTaskThatLoadsOrCompilesAModelRunsAtUserInitiated() throws {
        let files = SourceScan.files().filter {
            $0.hasPrefix("AwaazParakeet/") || $0 == "Awaaz/App/AppState.swift"
                || $0 == "Awaaz/Tools/Prewarm.swift"
        }
        for file in files {
            let count = Self.lowered(in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) starts \(count) tasks that load or compile a model below .userInitiated; the Neural Engine compiles at its client's priority and a first compile at utility took minutes (ADR 0002 D4)"
            )
        }
    }
}
