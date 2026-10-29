import Darwin
import Foundation
import os

/// One watch over one run of the app: waits for it to end, decides, and opens it again or not.
/// Every crash is recorded for the app to tell the person at its next launch; a crash the app
/// does not come back from (a crash loop, or an open that fails) is told at once, in an alert,
/// since no app is left to tell it. The app's ending, the clock, the history, the relaunch and
/// the alert are seams, so the tests run every decision with no process spawned and nothing
/// launched or shown.
struct RelaunchWatch {
    /// The app's name, for the alert: Awaaz or Awaaz Dev.
    var name: String
    /// Blocks until the app ends and says how; nil when the ending cannot be read.
    var waitForEnd: () -> Ending?
    var now: () -> Date
    var history: RelaunchHistory
    var crashes: CrashRecord
    /// Opens the app again; false when it could not be opened.
    var relaunch: () -> Bool
    /// Shows the person a message while the app is gone.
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

    /// The watch over this process's parent, the app at `bundle`, logging under the app's own
    /// subsystem; nil when the bundle has no identifier.
    static func live(bundle: URL) -> RelaunchWatch? {
        guard let app = Bundle(url: bundle), let id = app.bundleIdentifier else { return nil }
        let name =
            app.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? bundle.deletingPathExtension().lastPathComponent
        // The parent is read first thing: once the app is gone, it is launchd.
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

    /// Blocks until `pid` exits and returns its wait status, which the kernel hands to any
    /// process of the same user watching for the exit, not only the parent; nil when `pid` is
    /// already gone or the status is withheld.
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

    /// How long to wait before each try at opening the app: Launch Services can still take the
    /// crashed app for running for a moment after it is reaped, and then opens nothing
    /// (2026-10-28: open exited 1 at once after a second crash, and Awaaz stayed gone).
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

    /// Shows `message` in an alert of its own, from AppleScript, as the helper has no window:
    /// started and left, so the helper can end while the alert waits for the person.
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

    /// Runs a tool to its end: its exit status, and what it wrote to standard error; -1 when it
    /// could not be started.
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
