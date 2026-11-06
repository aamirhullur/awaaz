import AppKit
import Darwin
import Foundation
import Synchronization
import os

/// The last line of defence against a freeze: a thread of its own, outside Swift concurrency,
/// asks the main queue to answer every half second. When the main thread has not answered for
/// `stallLimit`, it writes `sample` of every thread to ~/Library/Logs/<app>/ for the diagnosis,
/// relaunches the app and exits, so a deadlock costs a few seconds, never the app until someone
/// force quits it (2026-10-02: Awaaz sat frozen on a deadlocked cancel until killed). It stands
/// the crash helper down first (`CrashRelaunch`), so the exit opens one app, not two.
///
/// It also watches the app's own CPU: a minute above `busyShare` of one core logs a fault and a
/// sample, once an hour at most, so a spike never goes unseen. Dictation, even a long locked
/// take, stays well under it.
///
/// Below a freeze, it logs every main thread answer later than `hitchLimit` as an error, at most
/// one each `hitchQuiet`, so a stutter the person feels leaves a line in the log. And it reads
/// the app's memory footprint each `memoryInterval`: the log gets it once an hour, and one above
/// `memoryCeiling` logs a fault and a `footprint` report, once in `memoryQuiet`, so a leak is
/// seen long before macOS kills the app for it. A fixed ceiling, not growth since launch: the
/// English models alone are over a gigabyte and load and unload with the settings.
///
/// Time is the uptime clock, which stops while the Mac sleeps. It still ran for 47.6 s that
/// Awaaz and Awaaz Dev did not, on a wake from hibernate with the battery run flat, and both
/// restarted at once with their main threads idle (2026-11-06). So a silence the last wake falls
/// inside is the sleep, not a freeze: it is logged and measured again from then, once a wake.
nonisolated final class HangWatchdog: Sendable {
    static let shared = HangWatchdog(
        stallLimit: stallLimit, interval: interval,
        onStall: { watchdog, seconds in watchdog.restartAfterStall(silentFor: seconds) })

    /// How long the main thread may go without answering before the app restarts. Nothing on
    /// the main thread may legitimately take a fraction of this.
    static let stallLimit: Duration = .seconds(5)
    /// How often the main thread is asked to answer.
    static let interval: Duration = .milliseconds(500)
    /// The CPU share of one core, sustained over `busyWindow`, that counts as a spike.
    static let busyShare = 0.5
    static let busyWindow: Duration = .seconds(60)
    /// How late a main thread answer may be before it is logged as a hitch.
    static let hitchLimit: Duration = .milliseconds(250)
    /// The least time between two hitch lines: a long hitch answers several pings late at once.
    static let hitchQuiet: Duration = .seconds(5)
    /// How often the footprint is read.
    static let memoryInterval: Duration = .seconds(60)
    /// The footprint that counts as a leak: over twice the most seen in use, models loaded
    /// (2026-10-28: 1.4 GB for Awaaz Dev, 1.2 GB of it the models).
    static let memoryCeiling: UInt64 = 3 << 30
    /// The least time between two reports of the footprint above the ceiling.
    static let memoryQuiet: Duration = .seconds(6 * 3600)
    /// How often the footprint goes in the log while under the ceiling.
    static let memoryLogEvery: Duration = .seconds(3600)

    /// The watchdog's time: the uptime a stall is measured on and the pause between checks. Its
    /// thread is outside Swift concurrency, so this is a plain pair of calls rather than a
    /// `Clock`. Tests pass their own, so a stall is a moved reading, not seconds of a blocked
    /// queue.
    nonisolated struct Time: Sendable {
        var now: @Sendable () -> DispatchTime = { DispatchTime.now() }
        var pause: @Sendable (Duration) -> Void = { Thread.sleep(forTimeInterval: $0.seconds) }
        /// How long ago the Mac last woke, nil when it has not slept since it started.
        var sinceWake: @Sendable () -> Duration? = { HangWatchdog.sinceLastWake() }
    }

    private struct State {
        var started = false
        var stopped = false
        /// Uptime of the last answer from the main thread.
        var answered = DispatchTime.now()
        var lastBusyReport: DispatchTime?
        var hitches = Quiet(every: hitchQuiet)
        var memory = MemoryWatch()
        /// The uptime of the wake a silence was last excused for.
        var excusedWake: UInt64?
    }

    private let state = Mutex(State())
    private let logger = Logger(subsystem: Logger.subsystem, category: "watchdog")
    private let limit: Duration
    private let every: Duration
    private let onStall: @Sendable (HangWatchdog, Double) -> Void
    private let watched: DispatchQueue
    private let time: Time

    /// A watchdog that calls `onStall` with the silent seconds once `watched` (the main queue,
    /// a private one in tests) has not answered for `stallLimit` of `time`; the app's restarts,
    /// a test's records.
    init(
        stallLimit: Duration, interval: Duration, watching watched: DispatchQueue = .main,
        time: Time = Time(), onStall: @escaping @Sendable (HangWatchdog, Double) -> Void
    ) {
        limit = stallLimit
        every = interval
        self.watched = watched
        self.time = time
        self.onStall = onStall
    }

    /// Starts watching; once.
    func start() {
        let first = state.withLock { state in
            defer { state.started = true }
            return !state.started
        }
        guard first else { return }
        let thread = Thread { [self] in run() }
        thread.name = "com.razah.awaaz.watchdog"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Stops the thread at its next check; for tests.
    func stop() {
        state.withLock { $0.stopped = true }
    }

    private func run() {
        var cpu = CPUSampler()
        state.withLock { $0.answered = time.now() }
        var lastMemoryRead: UInt64 = 0
        while !state.withLock({ $0.stopped }) {
            let asked = time.now()
            watched.async { [self] in
                let now = time.now()
                let late = Self.silentNanoseconds(since: asked, now: now)
                let logs = state.withLock { state in
                    state.answered = now
                    return late > Self.hitchLimit.nanoseconds
                        && state.hitches.allows(at: now.uptimeNanoseconds)
                }
                if logs {
                    logger.error("main thread hitch: answered \(late / 1_000_000) ms late")
                }
            }
            time.pause(every)
            let answered = state.withLock { $0.answered }
            let silent = Self.silentNanoseconds(since: answered, now: time.now())
            if silent > UInt64(limit.seconds * 1e9) {
                let now = time.now()
                let excused = state.withLock { $0.excusedWake }
                if let wake = Self.wakeToExcuse(
                    sinceWake: time.sinceWake(), silent: silent, now: now.uptimeNanoseconds,
                    excused: excused)
                {
                    logger.notice(
                        "main thread silent for \(Double(silent) / 1e9, format: .fixed(precision: 1)) s across a wake, not a freeze"
                    )
                    state.withLock { state in
                        state.excusedWake = wake
                        state.answered = now
                    }
                } else {
                    onStall(self, Double(silent) / 1e9)
                }
            }
            if let share = cpu.share(over: Self.busyWindow), share > Self.busyShare {
                reportBusy(share: share)
            }
            let uptime = DispatchTime.now().uptimeNanoseconds
            if uptime - lastMemoryRead >= Self.memoryInterval.nanoseconds,
                let footprint = Self.footprintBytes()
            {
                lastMemoryRead = uptime
                let verdict = state.withLock { $0.memory.check(footprint: footprint, at: uptime) }
                report(verdict, footprint: footprint)
            }
        }
    }

    /// The nanoseconds from the last answer to `now`, never below zero. The main thread can
    /// answer between the two reads, leaving an answer later than `now`; the plain unsigned
    /// subtraction trapped there and crashed the app (2026-10-22, twice).
    static func silentNanoseconds(since answered: DispatchTime, now: DispatchTime) -> UInt64 {
        let (silent, overflow) = now.uptimeNanoseconds
            .subtractingReportingOverflow(answered.uptimeNanoseconds)
        return overflow ? 0 : silent
    }

    /// The uptime of the wake `sinceWake` ago when it happened during a silence of `silent`
    /// nanoseconds and is not the `excused` one, else nil. A second either way allows for the
    /// wake being read on the wall clock and the silence on uptime, so the same wake read again
    /// is matched within a second too.
    static func wakeToExcuse(
        sinceWake: Duration?, silent: UInt64, now: UInt64, excused: UInt64?
    ) -> UInt64? {
        let slack: UInt64 = 1_000_000_000
        guard let sinceWake, sinceWake >= .zero, sinceWake.nanoseconds <= silent + slack,
            now >= sinceWake.nanoseconds
        else { return nil }
        let wake = now - sinceWake.nanoseconds
        if let excused, max(wake, excused) - min(wake, excused) <= slack { return nil }
        return wake
    }

    /// How long ago the Mac last woke, from the kernel's wake time; nil when it has not slept
    /// since it started or the time cannot be read.
    static func sinceLastWake() -> Duration? {
        var woke = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.waketime", &woke, &size, nil, 0) == 0, woke.tv_sec > 0 else {
            return nil
        }
        var now = timeval()
        gettimeofday(&now, nil)
        return .seconds(now.tv_sec - woke.tv_sec) + .microseconds(now.tv_usec - woke.tv_usec)
    }

    private func restartAfterStall(silentFor seconds: Double) {
        logger.fault(
            "main thread silent for \(seconds, format: .fixed(precision: 1)) s, restarting")
        if let file = Self.diagnosticFile(named: "freeze") {
            Self.sample(into: file)
            logger.fault(
                "freeze sample written to \(file.path(percentEncoded: false), privacy: .public)")
        }
        let bundle = Bundle.main.bundleURL.path(percentEncoded: false)
        let relaunch = Process()
        relaunch.executableURL = URL(filePath: "/bin/sh")
        // The shell outlives this process and opens the app once this one is gone, never two.
        relaunch.arguments = [
            "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; /usr/bin/open \"$0\"",
            bundle, "\(getpid())",
        ]
        // Detached from this process's pipes: a tool reading the app's output waits for every
        // holder of them to close, and the shell, waiting in turn for this process to be reaped,
        // held them for good (2026-10-29).
        relaunch.standardInput = FileHandle.nullDevice
        relaunch.standardOutput = FileHandle.nullDevice
        relaunch.standardError = FileHandle.nullDevice
        try? relaunch.run()
        CrashRelaunch.standDown()
        // No exit handlers: one might wait on the very lock the app is stuck on.
        _exit(1)
    }

    private func reportBusy(share: Double) {
        let report = state.withLock { state -> Bool in
            let now = DispatchTime.now()
            if let last = state.lastBusyReport,
                now.uptimeNanoseconds - last.uptimeNanoseconds < 3_600_000_000_000
            {
                return false
            }
            state.lastBusyReport = now
            return true
        }
        guard report else { return }
        logger.fault(
            "used \(Int(share * 100)) percent of a core for a minute")
        if let file = Self.diagnosticFile(named: "busy") {
            Self.sample(into: file)
            logger.fault(
                "busy sample written to \(file.path(percentEncoded: false), privacy: .public)")
        }
    }

    private func report(_ verdict: MemoryWatch.Verdict, footprint: UInt64) {
        let megabytes = footprint >> 20
        switch verdict {
        case .quiet:
            break
        case .log:
            logger.info("memory footprint \(megabytes) MB")
        case .overCeiling:
            logger.fault(
                "memory footprint \(megabytes) MB, over the \(Self.memoryCeiling >> 20) MB ceiling")
            if let file = Self.diagnosticFile(named: "memory") {
                Self.run("/usr/bin/footprint", ["\(getpid())"], into: file)
                logger.fault(
                    "memory report written to \(file.path(percentEncoded: false), privacy: .public)"
                )
            }
        }
    }

    /// The process's physical footprint in bytes, what Activity Monitor shows as Memory and
    /// what macOS weighs when memory runs short; nil when it cannot be read.
    static func footprintBytes() -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    /// Runs a tool to its end with its output in `file`.
    private static func run(_ tool: String, _ arguments: [String], into file: URL) {
        guard
            FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil),
            let handle = try? FileHandle(forWritingTo: file)
        else { return }
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = handle
        process.standardError = handle
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
    }

    /// ~/Library/Logs/<app name>/<kind>-<time>.txt, its folder created.
    private static func diagnosticFile(named kind: String) -> URL? {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Awaaz"
        let folder = URL.libraryDirectory.appending(path: "Logs").appending(path: name)
        guard
            (try? FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true)) != nil
        else { return nil }
        let stamp = Date.now.formatted(.iso8601).replacing(":", with: "-")
        return folder.appending(path: "\(kind)-\(stamp).txt")
    }

    /// A second of every thread's stack, by /usr/bin/sample, which needs no grant for its own
    /// user's process; attaching takes a few seconds more.
    private static func sample(into file: URL) {
        let sampler = Process()
        sampler.executableURL = URL(filePath: "/usr/bin/sample")
        sampler.arguments = [
            "\(getpid())", "1", "-file", file.path(percentEncoded: false),
        ]
        sampler.standardOutput = FileHandle.nullDevice
        sampler.standardError = FileHandle.nullDevice
        guard (try? sampler.run()) != nil else { return }
        sampler.waitUntilExit()
    }
}

/// The process's CPU time against uptime, as a share of one core over a trailing window.
nonisolated private struct CPUSampler {
    private var readings: [(uptime: UInt64, cpu: UInt64)] = []

    /// The share over `window` once a full window has been seen, else nil.
    mutating func share(over window: Duration) -> Double? {
        let now = (DispatchTime.now().uptimeNanoseconds, Self.cpuNanoseconds())
        readings.append(now)
        let span = UInt64(window.seconds * 1e9)
        while let first = readings.first, now.0 - first.uptime > span {
            readings.removeFirst()
        }
        guard let oldest = readings.first, now.0 - oldest.uptime >= span * 9 / 10 else {
            return nil
        }
        return Double(now.1 - oldest.cpu) / Double(now.0 - oldest.uptime)
    }

    private static func cpuNanoseconds() -> UInt64 {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user =
            UInt64(usage.ru_utime.tv_sec) * 1_000_000_000
            + UInt64(usage.ru_utime.tv_usec) * 1_000
        let system =
            UInt64(usage.ru_stime.tv_sec) * 1_000_000_000
            + UInt64(usage.ru_stime.tv_usec) * 1_000
        return user + system
    }
}

/// At most one event each `every`, on the uptime clock in nanoseconds.
nonisolated struct Quiet: Equatable {
    let every: Duration
    private var last: UInt64?

    init(every: Duration) {
        self.every = every
    }

    /// Whether an event at `now` may be told, and if so, the quiet starts again.
    mutating func allows(at now: UInt64) -> Bool {
        if let last, now - last < every.nanoseconds { return false }
        last = now
        return true
    }
}

/// What to do with each footprint read: log it once an hour under the ceiling, report it once
/// in `memoryQuiet` over it.
nonisolated struct MemoryWatch: Equatable {
    enum Verdict: Equatable {
        case quiet, log, overCeiling
    }

    var ceiling = HangWatchdog.memoryCeiling
    private var logs = Quiet(every: HangWatchdog.memoryLogEvery)
    private var reports = Quiet(every: HangWatchdog.memoryQuiet)

    mutating func check(footprint: UInt64, at now: UInt64) -> Verdict {
        if footprint > ceiling {
            return reports.allows(at: now) ? .overCeiling : .quiet
        }
        return logs.allows(at: now) ? .log : .quiet
    }
}

extension Duration {
    /// The duration in whole nanoseconds, for the uptime clock.
    nonisolated var nanoseconds: UInt64 {
        let (seconds, attoseconds) = components
        return UInt64(seconds) * 1_000_000_000 + UInt64(attoseconds / 1_000_000_000)
    }
}
