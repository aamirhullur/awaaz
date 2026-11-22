import AppKit
import Darwin
import Foundation
import Synchronization
import os

// ADR 0012 D16
nonisolated final class HangWatchdog: Sendable {
    static let shared = HangWatchdog(
        stallLimit: stallLimit, interval: interval,
        onStall: { watchdog, seconds in watchdog.restartAfterStall(silentFor: seconds) })

    // ADR 0012 D17
    static let stallLimit: Duration = .seconds(5)
    static let interval: Duration = .milliseconds(500)
    static let busyShare = 0.5
    static let busyWindow: Duration = .seconds(60)
    static let hitchLimit: Duration = .milliseconds(250)
    // ADR 0012 D18
    static let hitchQuiet: Duration = .seconds(5)
    static let memoryInterval: Duration = .seconds(60)
    // ADR 0012 D19
    static let memoryCeiling: UInt64 = 3 << 30
    static let memoryQuiet: Duration = .seconds(6 * 3600)
    static let memoryLogEvery: Duration = .seconds(3600)

    // ADR 0013 D77
    nonisolated struct Time: Sendable {
        var now: @Sendable () -> DispatchTime = { DispatchTime.now() }
        var pause: @Sendable (Duration) -> Void = { Thread.sleep(forTimeInterval: $0.seconds) }
        var sinceWake: @Sendable () -> Duration? = { HangWatchdog.sinceLastWake() }
    }

    private struct State {
        var started = false
        var stopped = false
        var answered = DispatchTime.now()
        var lastBusyReport: DispatchTime?
        var hitches = Quiet(every: hitchQuiet)
        var memory = MemoryWatch()
        var excusedWake: UInt64?
    }

    private let state = Mutex(State())
    private let logger = Logger(subsystem: Logger.subsystem, category: "watchdog")
    private let limit: Duration
    private let every: Duration
    private let onStall: @Sendable (HangWatchdog, Double) -> Void
    private let watched: DispatchQueue
    private let time: Time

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

    // ADR 0012 D20
    static func silentNanoseconds(since answered: DispatchTime, now: DispatchTime) -> UInt64 {
        let (silent, overflow) = now.uptimeNanoseconds
            .subtractingReportingOverflow(answered.uptimeNanoseconds)
        return overflow ? 0 : silent
    }

    // ADR 0012 D21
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
        // ADR 0012 D22
        relaunch.arguments = [
            "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; /usr/bin/open \"$0\"",
            bundle, "\(getpid())",
        ]
        // ADR 0012 D23
        relaunch.standardInput = FileHandle.nullDevice
        relaunch.standardOutput = FileHandle.nullDevice
        relaunch.standardError = FileHandle.nullDevice
        try? relaunch.run()
        CrashRelaunch.standDown()
        // ADR 0012 D24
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

    // ADR 0012 D25
    static func footprintBytes() -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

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

    // ADR 0012 D26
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

nonisolated private struct CPUSampler {
    private var readings: [(uptime: UInt64, cpu: UInt64)] = []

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

nonisolated struct Quiet: Equatable {
    let every: Duration
    private var last: UInt64?

    init(every: Duration) {
        self.every = every
    }

    mutating func allows(at now: UInt64) -> Bool {
        if let last, now - last < every.nanoseconds { return false }
        last = now
        return true
    }
}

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
    nonisolated var nanoseconds: UInt64 {
        let (seconds, attoseconds) = components
        return UInt64(seconds) * 1_000_000_000 + UInt64(attoseconds / 1_000_000_000)
    }
}
