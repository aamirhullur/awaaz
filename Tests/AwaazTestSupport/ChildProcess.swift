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

    public struct WriteFailed: Error, CustomStringConvertible {
        public let cause: String
        public let report: String
        public var description: String { "writing to the child failed (\(cause)): \(report)" }
    }

    public static let sigkillAfterSigterm = Duration.seconds(5)

    // ADR 0013 D423
    private static let launching = Mutex(())

    private static func keptFromChildren(_ handle: FileHandle) throws {
        guard fcntl(handle.fileDescriptor, F_SETFD, FD_CLOEXEC) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
        }
    }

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
        let (endings, sink) = AsyncStream.makeStream(of: (exited: Bool, status: Int32).self)
        process.terminationHandler = { process in
            sink.yield((process.terminationReason == .exit, process.terminationStatus))
            sink.finish()
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in Set([outputFile, errorsFile]) {
            FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil)
        }
        let child = process
        let launched: (input: FileHandle?, opened: [FileHandle])
        do {
            // ADR 0013 D423
            launched = try Self.launching.withLock { _ in
                var opened: [FileHandle] = []
                do {
                    let pipe = takesInput ? Pipe() : nil
                    if let pipe {
                        try Self.keptFromChildren(pipe.fileHandleForReading)
                        try Self.keptFromChildren(pipe.fileHandleForWriting)
                        // ADR 0013 D405
                        guard
                            fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1
                        else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL) }
                        child.standardInput = pipe
                    }
                    let written = try FileHandle(forWritingTo: outputFile)
                    opened.append(written)
                    let errors = errorsInOutput ? written : try FileHandle(forWritingTo: errorsFile)
                    if errors !== written { opened.append(errors) }
                    for handle in opened { try Self.keptFromChildren(handle) }
                    child.standardOutput = shown ?? written
                    child.standardError = errors
                    try child.run()
                    return (pipe?.fileHandleForWriting, opened)
                } catch {
                    for handle in opened { try? handle.close() }
                    throw error
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        input = launched.input
        let opened = launched.opened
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
        try onInput(refusedOnceEnded: true) { try $0.write(contentsOf: bytes) }
    }

    public func closeInput() throws {
        try onInput(refusedOnceEnded: false) { try $0.close() }
    }

    private func onInput(refusedOnceEnded: Bool, _ act: (FileHandle) throws -> Void) throws {
        guard let input else {
            throw WriteFailed(cause: "it was started without input: true", report: reportSoFar)
        }
        // ADR 0013 D412
        if refusedOnceEnded, let finished = ended.finished.withLock({ $0 }) {
            throw WriteFailed(cause: "the child has ended", report: finished.report)
        }
        do { try act(input) } catch {
            throw WriteFailed(cause: error.localizedDescription, report: reportSoFar)
        }
    }

    // ADR 0013 D405
    public func finished() async -> Finished {
        await withTaskCancellationHandler {
            await finishedRun.value
        } onCancel: {
            terminate(killingAfter: Self.sigkillAfterSigterm)
        }
    }

    public func finished(
        within limit: Duration, killingAfter grace: Duration = ChildProcess.sigkillAfterSigterm
    ) async -> Finished {
        let deadline = Task {
            try await Task.sleep(for: limit)
            guard process.isRunning else { return false }
            terminate(killingAfter: grace)
            return true
        }
        var finished = await finished()
        deadline.cancel()
        finished.stoppedPastDeadline = (try? await deadline.value) ?? false
        return finished
    }

    public func stop() async -> Finished {
        terminate(killingAfter: Self.sigkillAfterSigterm)
        return await finished()
    }

    private func terminate(killingAfter grace: Duration) {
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
