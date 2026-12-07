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
    }

    /// Holds every Meet signal at the door until opened.
    final class Gate: Sendable {
        private let state = Mutex<(open: Bool, waiting: [CheckedContinuation<Void, Never>])>(
            (false, []))

        func wait() async {
            await withCheckedContinuation { continuation in
                let open = state.withLock { state in
                    if !state.open { state.waiting.append(continuation) }
                    return state.open
                }
                if open { continuation.resume() }
            }
        }

        func open() {
            let waiting = state.withLock { state in
                state.open = true
                defer { state.waiting = [] }
                return state.waiting
            }
            for continuation in waiting { continuation.resume() }
        }
    }

    struct Signal: Sendable, Equatable {
        let signal: MeetSignal
        let call: Int
    }

    let calls: AsyncStream<Call>
    let signals: AsyncStream<Signal>
    private let signalSink: AsyncStream<Signal>.Continuation
    private let sink: AsyncStream<Call>.Continuation
    let statusAsked: AsyncStream<Void>
    private let statusSink: AsyncStream<Void>.Continuation
    let report: RemoteStatus
    let readsAllowed: Bool
    let refused: Set<Access>
    let gate: Gate?
    let answer: @Sendable (MeetingsRequest) throws(TranscribeFailure) -> Reply

    init(
        report: RemoteStatus = RemoteStatus(appVersion: "9.9", english: .ready, takeRunning: false),
        readsAllowed: Bool = true, refused: Set<Access> = [], gate: Gate? = nil,
        answer: @escaping @Sendable (MeetingsRequest) throws(TranscribeFailure) -> Reply = { _ in
            Reply()
        }
    ) {
        (calls, sink) = AsyncStream.makeStream(of: Call.self)
        (signals, signalSink) = AsyncStream.makeStream(of: Signal.self)
        self.refused = refused
        self.gate = gate
        (statusAsked, statusSink) = AsyncStream.makeStream(of: Void.self)
        self.report = report
        self.readsAllowed = readsAllowed
        self.answer = answer
    }

    func status() async -> RemoteStatus {
        statusSink.yield()
        return report
    }

    func allows(_ access: Access) async -> Bool {
        !refused.contains(access) && (access != .readMeetings || readsAllowed)
    }

    func finishSignals() { signalSink.finish() }

    func meet(_ signal: MeetSignal, call: Int) async {
        await gate?.wait()
        signalSink.yield(Signal(signal: signal, call: call))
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
                request: request, audio: audio, content: content, steps: stepSink, ending: ending))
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
