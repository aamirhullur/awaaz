import Foundation
import MachO
import Synchronization

// ADR 0013 D397
public enum TestingHelper {
    public struct NotTheTestingHelper: Error, CustomStringConvertible {
        public let arguments: [String]
        public var description: String {
            "run by \(arguments), not the testing helper this re-runs"
        }
    }

    public struct Outcome: Sendable {
        public let exited: Bool
        public let status: Int32
        public let errors: String
        public let timedOut: Bool

        // ADR 0014 D95
        public var ranATest: Bool {
            errors.matches(of: #/Test run with (\d+) tests? /#).contains { Int($0.1) ?? 0 > 0 }
        }
        public var succeeded: Bool { exited && status == 0 && !timedOut && ranATest }
        public var report: String {
            let end =
                timedOut ? "was stopped past its deadline" : exited ? "exited" : "died on signal"
            return "the child \(end) \(status)\(ranATest ? "" : ", having run no test"): \(errors)"
        }
    }

    private final class Child: @unchecked Sendable {
        let process: Process
        let stopped = Atomic<Bool>(false)

        init(_ process: Process) { self.process = process }

        func stop() {
            guard process.isRunning else { return }
            stopped.store(true, ordering: .releasing)
            process.terminate()
        }
    }

    // ADR 0012 D70
    @concurrent public static func run(
        filter: String, adding added: [String: String], within limit: Duration = .seconds(90)
    ) async throws -> Outcome {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--test-bundle-path"),
            index + 1 < arguments.count
        else { throw NotTheTestingHelper(arguments: arguments) }
        let errors = NSTemporaryDirectory() + "awaaz-helper-\(UUID().uuidString).stderr"
        FileManager.default.createFile(atPath: errors, contents: nil)
        defer { try? FileManager.default.removeItem(atPath: errors) }
        let child = Process()
        child.executableURL = URL(filePath: arguments[0])
        child.arguments = [
            "--test-bundle-path", arguments[index + 1], "--testing-library", "swift-testing",
            "--filter", filter,
        ]
        child.environment = environment(adding: added)
        child.standardOutput = FileHandle.nullDevice
        child.standardError = try FileHandle(forWritingTo: URL(filePath: errors))
        let (ended, sink) = AsyncStream.makeStream(of: Void.self)
        child.terminationHandler = { _ in sink.finish() }
        try child.run()
        let held = Child(child)
        let deadline = Task {
            try await Task.sleep(for: limit)
            held.stop()
        }
        for await _ in ended {}
        deadline.cancel()
        return Outcome(
            exited: child.terminationReason == .exit, status: child.terminationStatus,
            errors: (try? String(contentsOfFile: errors, encoding: .utf8)) ?? "",
            timedOut: held.stopped.load(ordering: .acquiring))
    }

    static func environment(adding added: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.merging(added) { $1 }
        let runtimes = sanitizerRuntimes()
        let kept = (environment["DYLD_INSERT_LIBRARIES"] ?? "").split(separator: ":").map(
            String.init)
        let inserted = runtimes + kept.filter { !runtimes.contains($0) }
        if !inserted.isEmpty {
            environment["DYLD_INSERT_LIBRARIES"] = inserted.joined(separator: ":")
        }
        return environment
    }

    static func sanitizerRuntimes() -> [String] {
        (0..<_dyld_image_count()).compactMap { image in
            guard let name = _dyld_get_image_name(image).map({ String(cString: $0) }) else {
                return nil
            }
            let file = URL(filePath: name).lastPathComponent
            return file.hasPrefix("libclang_rt.") && file.hasSuffix("_osx_dynamic.dylib")
                ? name : nil
        }
    }
}
