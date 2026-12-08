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

    public static func run(
        filter: String, adding added: [String: String]
    ) async throws
        -> ChildProcess.Finished
    {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--test-bundle-path"),
            index + 1 < arguments.count
        else { throw NotTheTestingHelper(arguments: arguments) }
        return try await ChildProcess.run(
            URL(filePath: arguments[0]),
            [
                "--test-bundle-path", arguments[index + 1], "--testing-library", "swift-testing",
                "--filter", filter,
            ],
            environment: environment(adding: added))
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
