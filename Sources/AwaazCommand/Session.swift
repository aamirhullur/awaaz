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
                return .failed.saying("awaaz could not open \(file): \(reason).")
            }
            audio = opened
        }
        defer { if let audio { close(audio) } }
        let client: RemoteClient
        do {
            client = try RemoteClient(path: socket)
        } catch .notRunning {
            return .notRunning.saying(Self.notReachable)
        } catch {
            return .failed.saying("Could not reach Awaaz at \(socket): \(error).")
        }
        defer { client.close() }
        let interrupted = OSAllocatedUnfairLock(initialState: false)
        var interrupt: (any DispatchSourceSignal)?
        defer { interrupt?.cancel() }
        switch invocation.action {
        case .status:
            client.send(.status)
        case .meetManifest:
            return .usage.saying(Invocation.usage)
        case .transcribe(_, let request):
            interrupt = Self.cancelOnInterrupt(client, interrupted: interrupted)
            client.send(.transcribe(request), file: audio)
        case .meetings(let request):
            client.send(.meetings(request))
        }
        var redrawn = false
        var meetings: [MeetingInfo] = []
        var lines: [MeetingLine] = []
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
                    write("\r\u{1B}[2K\(line)")
                    redrawn = true
                case .finished(let transcript):
                    if redrawn { write("\r\u{1B}[2K") }
                    if !invocation.json { say(shown(transcript.text)) }
                    return .done
                case .failed(let failure):
                    if redrawn { write("\n") }
                    // ADR 0015 D13
                    if failure == .cancelled, !interrupted.withLock({ $0 }) {
                        return .busy.saying(Outcome.takenBack)
                    }
                    if case .meetings(let request) = invocation.action {
                        return Outcome(failure).saying(Outcome.message(failure, reading: request))
                    }
                    return Outcome(failure).saying(Outcome.message(failure, locale: locale))
                case .rejected(let rejection):
                    return .failed.saying(
                        Outcome.message(rejection, ofRead: invocation.reads))
                case .text(let piece):
                    write(shown(piece))
                case .meeting(let meeting):
                    meetings.append(meeting)
                case .meetingLine(let line):
                    lines.append(line)
                case .done:
                    return show(meetings, lines)
                }
            }
            return .failed.saying("Awaaz closed the connection.")
        } catch let rejection as Rejection {
            return .failed.saying(Outcome.message(reading: rejection))
        } catch {
            return .failed.saying("Lost Awaaz: \(error).")
        }
    }

    func show(_ meetings: [MeetingInfo], _ lines: [MeetingLine]) -> Outcome {
        guard case .meetings(let request) = invocation.action else { return .done }
        switch request {
        case .list where invocation.json:
            writeJSON(Wire.json(meetings))
        case .list:
            if meetings.isEmpty { return .done.saying("Awaaz has no meetings yet.") }
            for meeting in meetings { say(Answer.row(meeting)) }
        case .show where invocation.json:
            guard let meeting = meetings.first else {
                return .failed.saying("Awaaz sent no meeting.")
            }
            writeJSON(Wire.json(Answer.Shown(meeting: meeting, lines: lines)))
        case .show:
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

    func shown(_ text: String) -> String {
        terminal ? Printable.cleaned(text, keepingLines: true) : text
    }

    // ADR 0015 D17
    func writeJSON(_ json: [UInt8]) {
        write(Answer.jsonLine(json))
    }

    func say(_ text: String) {
        write(text + "\n")
    }

    func write(_ text: String) {
        write(Array(text.utf8))
    }

    func write(_ bytes: [UInt8]) {
        FileHandle.standardOutput.write(Data(bytes))
    }
}
