import Foundation

// ADR 0013 D398
public final class ChildProcess: Sendable {
    public struct Finished: Sendable {
        public let exited: Bool
        public let status: Int32
        public let output: Data
        public let errors: String

        public var succeeded: Bool { exited && status == 0 }
        public var text: String { String(decoding: output, as: UTF8.self) }
        public var report: String {
            "the child \(exited ? "exited" : "died on signal") \(status), its stderr: \(errors)"
        }
    }

    public struct Failed: Error, CustomStringConvertible {
        public let finished: Finished
        public init(_ finished: Finished) { self.finished = finished }
        public var description: String { finished.report }
    }

    public let process = Process()
    public let input: FileHandle?
    public let folder: URL
    private let finishedRun: Task<Finished, Never>

    public init(
        _ executable: URL, _ arguments: [String] = [], environment: [String: String]? = nil,
        directory: URL? = nil, input takesInput: Bool = false, output shown: FileHandle? = nil,
        errorsInOutput: Bool = false
    ) throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-child-\(UUID().uuidString)")
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (outputFile, errorsFile) = (
            folder.appending(path: "out"), folder.appending(path: "err")
        )
        for file in [outputFile, errorsFile] {
            FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil)
        }
        let written = try FileHandle(forWritingTo: outputFile)
        let errors = errorsInOutput ? written : try FileHandle(forWritingTo: errorsFile)
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.currentDirectoryURL = directory
        process.standardOutput = shown ?? written
        process.standardError = errors
        let pipe = takesInput ? Pipe() : nil
        if let pipe { process.standardInput = pipe }
        input = pipe?.fileHandleForWriting
        let (ended, sink) = AsyncStream.makeStream(of: (exited: Bool, status: Int32).self)
        process.terminationHandler = { process in
            sink.yield((process.terminationReason == .exit, process.terminationStatus))
            sink.finish()
        }
        do {
            try process.run()
        } catch {
            try? written.close()
            try? errors.close()
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        finishedRun = Task {
            var end = (exited: false, status: Int32(-1))
            for await ending in ended { end = ending }
            try? written.close()
            try? errors.close()
            defer { try? FileManager.default.removeItem(at: folder) }
            let output = (try? Data(contentsOf: outputFile)) ?? Data()
            let errorsText =
                errorsInOutput
                ? String(decoding: output, as: UTF8.self)
                : String(decoding: (try? Data(contentsOf: errorsFile)) ?? Data(), as: UTF8.self)
            return Finished(
                exited: end.exited, status: end.status, output: output, errors: errorsText)
        }
    }

    public var isRunning: Bool { process.isRunning }

    public func finished() async -> Finished { await finishedRun.value }

    public func stop() async -> Finished {
        if process.isRunning { process.terminate() }
        return await finished()
    }

    public static func run(
        _ executable: URL, _ arguments: [String] = [], environment: [String: String]? = nil,
        directory: URL? = nil, errorsInOutput: Bool = false
    ) async throws -> Finished {
        try await ChildProcess(
            executable, arguments, environment: environment, directory: directory,
            errorsInOutput: errorsInOutput
        ).finished()
    }
}
