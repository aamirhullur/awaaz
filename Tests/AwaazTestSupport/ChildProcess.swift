import Foundation
import Synchronization

// ADR 0013 D401
public final class ChildProcess: Sendable {
    public struct Finished: Sendable {
        public let exited: Bool
        public let status: Int32
        public let output: Data
        public let errors: String
        public internal(set) var stoppedPastDeadline = false

        public var succeeded: Bool { exited && status == 0 }
        public var text: String { String(decoding: output, as: UTF8.self) }
        public var report: String {
            let end =
                stoppedPastDeadline
                ? "was stopped past its deadline" : exited ? "exited" : "died on signal"
            return "the child \(end) \(status), its stderr: \(errors)"
        }
    }

    public struct Failed: Error, CustomStringConvertible {
        public let finished: Finished
        public init(_ finished: Finished) { self.finished = finished }
        public var description: String { finished.report }
    }

    // keeps how the child ended once its scratch folder is gone
    private final class Ended: Sendable {
        let finished = Mutex<Finished?>(nil)
    }

    public let process = Process()
    public let input: FileHandle?
    public let folder: URL
    private let errorsFile: URL
    private let ended: Ended
    private let finishedRun: Task<Finished, Never>

    public init(
        _ executable: URL, _ arguments: [String] = [], environment: [String: String]? = nil,
        directory: URL? = nil, input takesInput: Bool = false, output shown: FileHandle? = nil,
        errorsInOutput: Bool = false
    ) throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-child-\(UUID().uuidString)")
        self.folder = folder
        let outputFile = folder.appending(path: "out")
        let errorsFile = errorsInOutput ? outputFile : folder.appending(path: "err")
        self.errorsFile = errorsFile
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.currentDirectoryURL = directory
        let pipe = takesInput ? Pipe() : nil
        if let pipe { process.standardInput = pipe }
        input = pipe?.fileHandleForWriting
        let (endings, sink) = AsyncStream.makeStream(of: (exited: Bool, status: Int32).self)
        process.terminationHandler = { process in
            sink.yield((process.terminationReason == .exit, process.terminationStatus))
            sink.finish()
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var opened: [FileHandle] = []
        do {
            for file in Set([outputFile, errorsFile]) {
                FileManager.default.createFile(
                    atPath: file.path(percentEncoded: false), contents: nil)
            }
            let written = try FileHandle(forWritingTo: outputFile)
            opened.append(written)
            let errors = errorsInOutput ? written : try FileHandle(forWritingTo: errorsFile)
            if errors !== written { opened.append(errors) }
            process.standardOutput = shown ?? written
            process.standardError = errors
            try process.run()
        } catch {
            for handle in opened { try? handle.close() }
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        let ended = Ended()
        self.ended = ended
        finishedRun = Task { [opened] in
            var end = (exited: false, status: Int32(-1))
            for await ending in endings { end = ending }
            for handle in opened { try? handle.close() }
            let output = (try? Data(contentsOf: outputFile)) ?? Data()
            let errors = errorsInOutput ? output : (try? Data(contentsOf: errorsFile)) ?? Data()
            let finished = Finished(
                exited: end.exited, status: end.status, output: output,
                errors: String(decoding: errors, as: UTF8.self))
            ended.finished.withLock { $0 = finished }
            try? FileManager.default.removeItem(at: folder)
            return finished
        }
    }

    public var isRunning: Bool { process.isRunning }

    // the child's stderr up to now, for a failure before the test waits for the child
    public var errorsSoFar: String {
        if let errors = try? Data(contentsOf: errorsFile) {
            return String(decoding: errors, as: UTF8.self)
        }
        return ended.finished.withLock { $0?.errors } ?? ""
    }

    public var reportSoFar: String {
        ended.finished.withLock { $0?.report }
            ?? "the child is still running, its stderr so far: \(errorsSoFar)"
    }

    public func finished() async -> Finished { await finishedRun.value }

    public func finished(within limit: Duration) async -> Finished {
        let deadline = Task {
            try await Task.sleep(for: limit)
            guard process.isRunning else { return false }
            process.terminate()
            return true
        }
        var finished = await finished()
        deadline.cancel()
        finished.stoppedPastDeadline = (try? await deadline.value) ?? false
        return finished
    }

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
