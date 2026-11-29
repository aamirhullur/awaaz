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
        "Awaaz is not running, or Let other apps use awaaz is off in its Settings, General."

    func run() async -> Outcome {
        var audio: Int32?
        if case .transcribe(let file, _) = invocation.action {
            let opened = open(file, O_RDONLY | O_CLOEXEC)
            guard opened >= 0 else {
                let reason =
                    errno == ENOENT
                    ? "it does not exist" : String(cString: strerror(errno)).lowercased()
                if invocation.json {
                    write(Wire.line(.failed(.fileUnreadable)), to: .standardOutput)
                }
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
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        defer { interrupt.cancel() }
        interrupt.setEventHandler {
            interrupted.withLock { $0 = true }
            client.send(.cancel)
            signal(SIGINT, SIG_DFL)
        }
        interrupt.activate()
        switch invocation.action {
        case .status:
            client.send(.status)
        case .transcribe(_, let request):
            signal(SIGINT, SIG_IGN)
            client.send(.transcribe(request), file: audio)
        }
        var redrawn = false
        do {
            for try await event in client.events {
                if invocation.json { write(Wire.line(event), to: .standardOutput) }
                switch event {
                case .status(let status):
                    if !invocation.json { say(describe(status)) }
                    return .done
                case .update(let update):
                    guard !invocation.json, terminal else { continue }
                    let line = LiveLine.fitting(update.text, columns: columns)
                    write(Array("\r\u{1B}[2K\(line)".utf8), to: .standardOutput)
                    redrawn = true
                case .finished(let transcript):
                    if redrawn { write(Array("\r\u{1B}[2K".utf8), to: .standardOutput) }
                    if !invocation.json { say(transcript.text) }
                    return .done
                case .failed(let failure):
                    if redrawn { write(Array("\n".utf8), to: .standardOutput) }
                    // ADR 0015 D13
                    if failure == .cancelled, !interrupted.withLock({ $0 }) {
                        return complain(Outcome.takenBack, .busy)
                    }
                    return complain(Outcome.message(failure, locale: locale), Outcome(failure))
                case .rejected(let rejection):
                    return complain(Outcome.message(rejection), .failed)
                }
            }
            return complain("Awaaz closed the connection.", .failed)
        } catch let rejection as Rejection {
            return complain(Outcome.message(reading: rejection), .failed)
        } catch {
            return complain("Lost Awaaz: \(error).", .failed)
        }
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
        let take = status.takeRunning ? "busy with a take or a request" : "idle"
        return "Awaaz \(status.appVersion), protocol \(remoteProtocolVersion): \(english), \(take)"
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
