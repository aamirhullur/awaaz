import AwaazCore
import AwaazRemote
import Darwin
import Dispatch
import Foundation
import os

struct Session {
    let invocation: Invocation
    let socket: String
    let terminal = isatty(STDOUT_FILENO) == 1

    static let notReachable =
        "Awaaz is not running, or every switch in its Settings, General, Other apps is off."

    func run() async -> Outcome {
        var audio: Int32?
        if case .transcribe(let file, _) = invocation.action {
            let opened = open(file, O_RDONLY | O_CLOEXEC)
            guard opened >= 0 else {
                let reason =
                    errno == ENOENT
                    ? "it does not exist" : String(cString: strerror(errno)).lowercased()
                if invocation.json { writeJSON(Wire.line(.failed(.fileUnreadable))) }
                return complain("awaaz could not open \(file): \(reason).", .failed)
            }
            audio = opened
        }
        defer { if let audio { close(audio) } }
        let client: RemoteClient
        do {
            client = try RemoteClient(path: socket)
        } catch .notRunning {
            return complain(Self.notReachable, .notRunning)
        } catch {
            return complain("Could not reach Awaaz at \(socket): \(error).", .failed)
        }
        defer { client.close() }
        let interrupted = OSAllocatedUnfairLock(initialState: false)
        var interrupt: (any DispatchSourceSignal)?
        defer { interrupt?.cancel() }
        switch invocation.action {
        case .status:
            client.send(.status)
        case .meetManifest:
            return complain(Invocation.usage, .usage)
        case .transcribe(_, let request):
            interrupt = Self.cancelOnInterrupt(client, interrupted: interrupted)
            client.send(.transcribe(request), file: audio)
        case .meetings(let request):
            client.send(.meetings(request))
        }
        var redrawn = false
        var answer = Answer()
        do {
            for try await event in client.events {
                if invocation.json, !invocation.reads { writeJSON(Wire.line(event)) }
                switch event {
                case .status(let status):
                    if !invocation.json { say(describe(status)) }
                    return .done
                case .update(let update):
                    guard !invocation.json, terminal else { continue }
                    let line = LiveLine.fitting(
                        Printable.cleaned(update.text, keepingLines: false), columns: columns)
                    write(Array("\r\u{1B}[2K\(line)".utf8), to: .standardOutput)
                    redrawn = true
                case .finished(let transcript):
                    if redrawn { write(Array("\r\u{1B}[2K".utf8), to: .standardOutput) }
                    if !invocation.json {
                        say(
                            terminal
                                ? Printable.cleaned(transcript.text, keepingLines: true)
                                : transcript.text)
                    }
                    return .done
                case .failed(let failure):
                    if redrawn { write(Array("\n".utf8), to: .standardOutput) }
                    // ADR 0015 D13
                    if failure == .cancelled, !interrupted.withLock({ $0 }) {
                        return complain(Outcome.takenBack, .busy)
                    }
                    if case .meetings(let request) = invocation.action {
                        return complain(
                            Outcome.message(failure, reading: request), Outcome(failure))
                    }
                    return complain(Outcome.message(failure, locale: locale), Outcome(failure))
                case .rejected(let rejection) where invocation.reads:
                    return complain(Outcome.message(refusingRead: rejection), .failed)
                case .rejected(let rejection):
                    return complain(Outcome.message(rejection), .failed)
                case .text(let piece):
                    let shown = terminal ? Printable.cleaned(piece, keepingLines: true) : piece
                    write(Array(shown.utf8), to: .standardOutput)
                case .meeting, .meetingLine:
                    answer.append(event)
                case .done:
                    return show(answer)
                }
            }
            return complain("Awaaz closed the connection.", .failed)
        } catch let rejection as Rejection {
            return complain(Outcome.message(reading: rejection), .failed)
        } catch {
            return complain("Lost Awaaz: \(error).", .failed)
        }
    }

    func show(_ answer: Answer) -> Outcome {
        guard case .meetings(let request) = invocation.action else { return .done }
        switch (request, invocation.json) {
        case (.list, true):
            writeJSON(Answer.json(answer.meetings))
        case (.list, false):
            if answer.meetings.isEmpty { return complain("Awaaz has no meetings yet.", .done) }
            for meeting in answer.meetings { say(Answer.row(meeting)) }
        case (.show, true):
            guard let meeting = answer.meetings.first else {
                return complain("Awaaz sent no meeting.", .failed)
            }
            writeJSON(Answer.json(Answer.Shown(meeting: meeting, lines: answer.lines)))
        case (.show, false):
            break
        }
        return .done
    }

    var columns: Int {
        var size = winsize()
        guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_col > 0 else { return 80 }
        return Int(size.ws_col)
    }

    var locale: String? {
        guard case .transcribe(_, let request) = invocation.action else { return nil }
        return request.locale
    }

    func describe(_ status: RemoteStatus) -> String {
        let english =
            switch status.english {
            case .ready: "English models ready"
            case .preparing: "English models preparing"
            case .missing: "English models missing"
            }
        let take =
            status.takeRunning ? "busy with a take, a request or the end of a meeting" : "idle"
        return "Awaaz \(status.appVersion), protocol \(remoteProtocolVersion): \(english), \(take)"
    }

    static func cancelOnInterrupt(
        _ client: RemoteClient, interrupted: OSAllocatedUnfairLock<Bool>
    ) -> any DispatchSourceSignal {
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        interrupt.setEventHandler {
            interrupted.withLock { $0 = true }
            client.send(.cancel)
            signal(SIGINT, SIG_DFL)
        }
        interrupt.activate()
        return interrupt
    }

    // ADR 0015 D17
    func writeJSON(_ json: [UInt8]) {
        write(Answer.jsonLine(json), to: .standardOutput)
    }

    func say(_ text: String) {
        write(Array((text + "\n").utf8), to: .standardOutput)
    }

    func complain(_ message: String, _ outcome: Outcome) -> Outcome {
        write(Array((message + "\n").utf8), to: .standardError)
        return outcome
    }

    func write(_ bytes: [UInt8], to handle: FileHandle) {
        handle.write(Data(bytes))
    }
}
