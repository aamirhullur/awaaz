import AwaazCore
import AwaazRemote
import Darwin
import Foundation
import Synchronization

final class FakeHearing: RemoteHearing {
    enum Step: Sendable {
        case update(TranscriptUpdate)
        case finish(Transcript)
        case fail(TranscribeFailure)
    }

    enum Ending: Sendable, Equatable {
        case finished
        case failed(TranscribeFailure)
    }

    struct Call: Sendable {
        let request: TranscribeRequest
        let audio: Int32
        let content: [UInt8]
        let steps: AsyncStream<Step>.Continuation
        let ending: AsyncStream<Ending>
        let updates: @Sendable (TranscriptUpdate) -> Void
    }

    let calls: AsyncStream<Call>
    private let sink: AsyncStream<Call>.Continuation
    let statusAsked: AsyncStream<Void>
    private let statusSink: AsyncStream<Void>.Continuation
    let report: RemoteStatus
    let allowed: Set<Access>
    private let asked = Mutex<[Ask]>([])
    let answer: @Sendable (MeetingsRequest) throws(TranscribeFailure) -> Reply

    init(
        report: RemoteStatus = RemoteStatus(appVersion: "9.9", english: .ready, takeRunning: false),
        allowed: Set<Access> = Set(Access.allCases),
        answer: @escaping @Sendable (MeetingsRequest) throws(TranscribeFailure) -> Reply = { _ in
            Reply()
        }
    ) {
        (calls, sink) = AsyncStream.makeStream(of: Call.self)
        (statusAsked, statusSink) = AsyncStream.makeStream(of: Void.self)
        self.report = report
        self.allowed = allowed
        self.answer = answer
    }

    func status() async -> RemoteStatus {
        statusSink.yield()
        return report
    }

    var asks: [Ask] { asked.withLock { $0 } }

    func allows(_ ask: Ask) async -> Bool {
        asked.withLock { $0.append(ask) }
        return allowed.contains(ask.access)
    }

    func meetings(_ request: MeetingsRequest) async throws(TranscribeFailure) -> Reply {
        try answer(request)
    }

    func transcribe(
        _ request: TranscribeRequest, audio: Int32,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript {
        var content = [UInt8](repeating: 0, count: 64)
        let count = content.withUnsafeMutableBytes { pread(audio, $0.baseAddress, $0.count, 0) }
        content = Array(content.prefix(max(count, 0)))
        let (steps, stepSink) = AsyncStream.makeStream(of: Step.self)
        let (ending, endingSink) = AsyncStream.makeStream(of: Ending.self)
        defer { endingSink.finish() }
        sink.yield(
            Call(
                request: request, audio: audio, content: content, steps: stepSink, ending: ending,
                updates: updates))
        for await step in steps {
            switch step {
            case .update(let update):
                updates(update)
            case .finish(let transcript):
                endingSink.yield(.finished)
                return transcript
            case .fail(let failure):
                endingSink.yield(.failed(failure))
                throw failure
            }
        }
        endingSink.yield(.failed(.cancelled))
        throw .cancelled
    }
}

extension AsyncStream {
    func first() async -> Element? {
        for await element in self { return element }
        return nil
    }
}
