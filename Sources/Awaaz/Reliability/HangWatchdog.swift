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
    static let busyQuiet: Duration = .seconds(3600)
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
        var busy = BusyWatch()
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

    // ADR 0012 D77
    func hears(_ work: BusyWatch.Work, _ isOn: Bool) {
        state.withLock { $0.busy.hears(work, isOn) }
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
            if silent > limit.nanoseconds {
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
        writeReport(.stall)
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
        // ADR 0012 D24
        Quit.cutOff(1)
    }

    private func reportBusy(share: Double) {
        let isDue = state.withLock { $0.busy.allows(at: DispatchTime.now().uptimeNanoseconds) }
        guard isDue else { return }
        logger.fault("used \(Int(share * 100)) percent of a core for a minute")
        writeReport(.busy)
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
            writeReport(.memory)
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

    nonisolated private enum Report: String {
        case stall = "freeze"
        case busy
        case memory
    }

    private func writeReport(_ report: Report) {
        guard let file = Self.diagnosticFile(for: report) else { return }
        let path = file.path(percentEncoded: false)
        let kind: String
        switch report {
        case .stall, .busy:
            kind = "sample"
            // ADR 0012 D26
            Self.run("/usr/bin/sample", ["\(getpid())", "1", "-file", path], to: .nullDevice)
        case .memory:
            kind = "report"
            guard FileManager.default.createFile(atPath: path, contents: nil),
                let handle = try? FileHandle(forWritingTo: file)
            else { break }
            Self.run("/usr/bin/footprint", ["\(getpid())"], to: handle)
            try? handle.close()
        }
        logger.fault(
            "\(report.rawValue, privacy: .public) \(kind, privacy: .public) written to \(path, privacy: .public)"
        )
    }

    private static func run(_ tool: String, _ arguments: [String], to output: FileHandle) {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
    }

    private static func diagnosticFile(for report: Report) -> URL? {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Awaaz"
        let folder = URL.libraryDirectory.appending(path: "Logs").appending(path: name)
        guard
            (try? FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true)) != nil
        else { return nil }
        let stamp = Date.now.formatted(.iso8601).replacing(":", with: "-")
        return folder.appending(path: "\(report.rawValue)-\(stamp).txt")
    }
}

nonisolated private struct CPUSampler {
    private var readings: [(uptime: UInt64, cpu: UInt64)] = []

    mutating func share(over window: Duration) -> Double? {
        let now = (
            DispatchTime.now().uptimeNanoseconds, clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        )
        readings.append(now)
        let span = window.nanoseconds
        while let first = readings.first, now.0 - first.uptime > span {
            readings.removeFirst()
        }
        guard let oldest = readings.first, now.0 - oldest.uptime >= span * 9 / 10 else {
            return nil
        }
        return Double(now.1 - oldest.cpu) / Double(now.0 - oldest.uptime)
    }
}

nonisolated struct Quiet {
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

// ADR 0012 D77
nonisolated struct BusyWatch {
    enum Work {
        case take, meeting
    }

    private var reports = Quiet(every: HangWatchdog.busyQuiet)
    private var heard: Set<Work> = []

    mutating func hears(_ work: Work, _ isOn: Bool) {
        if isOn { heard.insert(work) } else { heard.remove(work) }
    }

    mutating func allows(at now: UInt64) -> Bool {
        heard.isEmpty && reports.allows(at: now)
    }
}

nonisolated struct MemoryWatch {
    enum Verdict: Equatable {
        case quiet, log, overCeiling
    }

    private var logs = Quiet(every: HangWatchdog.memoryLogEvery)
    private var reports = Quiet(every: HangWatchdog.memoryQuiet)

    mutating func check(footprint: UInt64, at now: UInt64) -> Verdict {
        if footprint > HangWatchdog.memoryCeiling {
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
