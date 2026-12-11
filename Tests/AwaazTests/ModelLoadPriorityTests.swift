import Foundation
import Testing

// ADR 0002 D4
@Suite(.scan) nonisolated struct ModelLoadPriorityTests {
    static var task: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"(?:^|[^\w.])(?:_Concurrency\s*\.\s*)?Task(\s*\.\s*detached)?\s*(\((?<arguments>[^()]*(\([^()]*\))?[^()]*)\))?\s*\{"#
        )
    }
    static var loads: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\b(warmUp|loadLive|loadWhole|load|compileModel)\s*\(|\bPrewarm\s*\.\s*run\b|\bMLModel\s*\("#
        )
    }

    static func lowered(in text: String) -> [String] {
        let code = SourceScan.code(text)
        let bytes = Array(code.utf8)
        return code.matches(of: task).compactMap { match in
            let open = code.utf8.distance(from: code.startIndex, to: match.range.upperBound) - 1
            let body = String(
                decoding: bytes[open...IdleFreeTests.closing(bytes, from: open)], as: UTF8.self)
            guard body.contains(loads),
                !code[match.range].contains(SourceScan.regex(#"priority\s*:\s*\.userInitiated\b"#))
            else { return nil }
            return SourceScan.tidy(String(code[match.range]))
        }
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
            _Concurrency.Task { await unified.warmUp() }
            Task
                .detached { try await recognizer.loadWhole() }
            // Task { await unified.warmUp() }
            """
        #expect(
            Self.lowered(in: code) == [
                "Task {", "Task.detached(priority: .utility) {", "_Concurrency.Task {",
                "Task .detached {",
            ])
    }

    @Test func everyTaskThatLoadsOrCompilesAModelRunsAtUserInitiated() throws {
        let files = SourceScan.files().filter {
            $0.hasPrefix("AwaazParakeet/") || $0 == "Awaaz/App/AppState.swift"
                || $0 == "Awaaz/Tools/Prewarm.swift"
        }
        for file in files {
            for task in Self.lowered(in: try SourceScan.text(of: file)) {
                Issue.record(
                    "\(file): \(task) loads or compiles a model below .userInitiated; the Neural Engine compiles at its client's priority and a first compile at utility took minutes (ADR 0002 D4; a load reached through a synchronous helper called from the task is out of this scan's reach)"
                )
            }
        }
    }
}
