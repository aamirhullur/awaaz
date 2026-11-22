import Darwin
import Foundation
import os

// ADR 0012 D36
struct RelaunchWatch {
    var name: String
    // ADR 0010 D81
    var waitForEnd: () -> Ending?
    var now: () -> Date
    var history: RelaunchHistory
    var crashes: CrashRecord
    var relaunch: () -> Bool
    var alert: (String) -> Void
    var logger: Logger

    @discardableResult
    func run() -> Verdict {
        guard let ending = waitForEnd() else {
            logger.error("could not read how the app ended, not relaunching")
            return .leave
        }
        let now = now()
        let recent = RelaunchPolicy.recent(history.load(), at: now)
        let verdict = RelaunchPolicy.verdict(for: ending, after: recent, at: now)
        let reason = ending.description
        let limit = RelaunchPolicy.limit
        switch verdict {
        case .leave:
            logger.info("ended on purpose, \(reason, privacy: .public), not relaunching")
        case .relaunch:
            history.save(recent + [now])
            crashes.append(at: now, reason: reason)
            logger.error(
                "crashed, \(reason, privacy: .public), relaunching, \(recent.count + 1) of \(limit) in 2 minutes"
            )
            if !relaunch() {
                logger.fault("crashed and could not be opened again")
                alert(Self.couldNotReopen(name))
            }
        case .giveUp:
            crashes.append(at: now, reason: reason)
            logger.fault(
                "crashed, \(reason, privacy: .public), after \(limit) relaunches in 2 minutes: a crash loop, not relaunching"
            )
            alert(Self.crashLoop(name))
        }
        return verdict
    }
}

extension RelaunchWatch {
    static func couldNotReopen(_ name: String) -> String {
        "\(name) crashed and could not open again. Open it from Applications to get it back."
    }

    static func crashLoop(_ name: String) -> String {
        "\(name) crashed \(RelaunchPolicy.limit + 1) times in 2 minutes, so it stayed closed. Open it from Applications to get it back."
    }

    // ADR 0010 D82
    static func live(bundle: URL) -> RelaunchWatch? {
        guard let app = Bundle(url: bundle), let id = app.bundleIdentifier else { return nil }
        let name =
            app.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? bundle.deletingPathExtension().lastPathComponent
        // ADR 0012 D37
        let parent = getppid()
        let logger = Logger(subsystem: id, category: "watchdog")
        let defaults = id == Bundle.main.bundleIdentifier ? .standard : UserDefaults(suiteName: id)
        guard let defaults else { return nil }
        return RelaunchWatch(
            name: name,
            waitForEnd: { waitForExit(of: parent) },
            now: { Date.now },
            history: RelaunchHistory(defaults: defaults),
            crashes: CrashRecord(defaults: defaults),
            relaunch: { open(bundle, after: parent, logger: logger) },
            alert: { show($0, title: "\(name) is closed", logger: logger) },
            logger: logger)
    }

    // ADR 0012 D38
    static func waitForExit(of pid: pid_t) -> Ending? {
        guard pid > 1 else { return nil }
        let queue = kqueue()
        guard queue >= 0 else { return nil }
        defer { close(queue) }
        var change = kevent(
            ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
            fflags: NOTE_EXIT | UInt32(NOTE_EXITSTATUS), data: 0, udata: nil)
        guard kevent(queue, &change, 1, nil, 0, nil) == 0 else { return nil }
        var event = kevent()
        var count: Int32
        repeat {
            count = kevent(queue, nil, 0, &event, 1, nil)
        } while count == -1 && errno == EINTR
        guard count == 1, event.fflags & UInt32(NOTE_EXITSTATUS) != 0 else { return nil }
        return Ending(waitStatus: Int32(truncatingIfNeeded: event.data))
    }

    // ADR 0012 D39
    static let openDelays: [TimeInterval] = [0, 1, 2, 4]

    /// Opens the bundle the normal way, through Launch Services, so the app keeps its own
    /// grants, as the watchdog's freeze restart does. It first waits, 5 s at most, for the
    /// crashed process to be reaped, then tries `openDelays` times; true once open succeeds.
    static func open(_ bundle: URL, after pid: pid_t, logger: Logger) -> Bool {
        var waited = 0
        while kill(pid, 0) == 0, waited < 50 {
            usleep(100_000)
            waited += 1
        }
        for (attempt, delay) in openDelays.enumerated() {
            if delay > 0 { usleep(useconds_t(delay * 1_000_000)) }
            let (status, error) = run("/usr/bin/open", [bundle.path(percentEncoded: false)])
            if status == 0 { return true }
            logger.error(
                "open failed, try \(attempt + 1) of \(openDelays.count), exit status \(status): \(error, privacy: .public)"
            )
        }
        return false
    }

    // ADR 0012 D40
    static func show(_ message: String, title: String, logger: Logger) {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let script = "display alert \(quoted(title)) message \(quoted(message)) as critical"
        let shower = Process()
        shower.executableURL = URL(filePath: "/usr/bin/osascript")
        shower.arguments = ["-e", script]
        do {
            try shower.run()
        } catch {
            logger.error(
                "could not show the alert: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let output = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: output, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (process.terminationStatus, text)
    }
}
