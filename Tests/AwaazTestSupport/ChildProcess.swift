import Foundation
import Synchronization

// ADR 0013 D405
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

    // a write the child can no longer take, with what the child said so far
    public struct WriteFailed: Error, CustomStringConvertible {
        public let cause: String
        public let report: String
        public var description: String { "writing to the child failed (\(cause)): \(report)" }
    }

    // how long a child has to end after SIGTERM before it gets SIGKILL
    public static let grace = Duration.seconds(5)

    // keeps how the child ended once its scratch folder is gone
    private final class Ended: Sendable {
        let finished = Mutex<Finished?>(nil)
    }

    public let process = Process()
    private let input: FileHandle?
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
        if let pipe {
            // a write to a child that is gone throws EPIPE; SIGPIPE would end the whole test run
            guard fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
            }
            process.standardInput = pipe
        }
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

    // ADR 0013 D405
    public func write(_ bytes: some DataProtocol) throws {
        try onInput { try $0.write(contentsOf: bytes) }
    }

    public func closeInput() throws {
        try onInput { try $0.close() }
    }

    private func onInput(_ act: (FileHandle) throws -> Void) throws {
        guard let input else {
            throw WriteFailed(cause: "it was started without input: true", report: reportSoFar)
        }
        do { try act(input) } catch {
            throw WriteFailed(cause: error.localizedDescription, report: reportSoFar)
        }
    }

    // a cancelled wait, as a test past its time limit, stops the child and still reports
    public func finished() async -> Finished {
        await withTaskCancellationHandler {
            await finishedRun.value
        } onCancel: {
            terminate(grace: Self.grace)
        }
    }

    public func finished(
        within limit: Duration, grace: Duration = ChildProcess.grace
    ) async -> Finished {
        let deadline = Task {
            try await Task.sleep(for: limit)
            guard process.isRunning else { return false }
            terminate(grace: grace)
            return true
        }
        var finished = await finished()
        deadline.cancel()
        finished.stoppedPastDeadline = (try? await deadline.value) ?? false
        return finished
    }

    public func stop() async -> Finished {
        terminate(grace: Self.grace)
        return await finished()
    }

    // SIGTERM, then SIGKILL for a child still running after the grace
    private func terminate(grace: Duration) {
        guard process.isRunning else { return }
        process.terminate()
        Task { [process] in
            try? await Task.sleep(for: grace)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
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
