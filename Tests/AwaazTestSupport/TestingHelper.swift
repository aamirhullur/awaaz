import Foundation
import MachO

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

        public var succeeded: Bool { exited && status == 0 }
        public var report: String {
            "the child \(exited ? "exited" : "died on signal") \(status): \(errors)"
        }
    }

    public static func run(filter: String, adding added: [String: String]) throws -> Outcome {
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
        try child.run()
        child.waitUntilExit()
        return Outcome(
            exited: child.terminationReason == .exit, status: child.terminationStatus,
            errors: (try? String(contentsOfFile: errors, encoding: .utf8)) ?? "")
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
