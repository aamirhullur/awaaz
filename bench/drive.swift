import AppKit
import Darwin

setvbuf(stdout, nil, _IOLBF, 0)
let bundleID = "com.razah.awaaz.e2e.dev"
let environment = ProcessInfo.processInfo.environment
var bundle = URL(filePath: environment["BENCH_APP"]!)
let out = URL(filePath: environment["BENCH_OUT"]!)
let speech = environment["BENCH_SPEECH"]!

func say(_ line: String) { print("BENCH \(line)") }

func send(_ text: String) {
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("\(bundleID).bench"), object: text, userInfo: nil,
        deliverImmediately: true)
}

func key(_ down: Bool) {
    let now = ProcessInfo.processInfo.systemUptime
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("\(bundleID).keys"), object: nil,
        userInfo: ["keys": [down ? "press" : "release"], "times": [now]], deliverImmediately: true)
}

func rest(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@discardableResult
func shell(_ command: String) -> String {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/bash")
    process.arguments = ["-c", command]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return "\(error)" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func serverCPU() -> Double {
    let text = shell("ps -axo time=,comm= | grep '/WindowServer$' | awk '{print $1}'")
    return text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").reduce(0) {
        $0 * 60 + (Double($1) ?? 0)
    }
}

final class Run {
    let name: String
    let root: URL
    var pid: pid_t = 0
    var count = 0

    init(_ name: String) {
        self.name = name
        root = out.appending(path: "root-\(name)")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    var notes: [String] {
        ((try? String(contentsOf: root.appending(path: "bench.txt"), encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }

    var pastes: [Double] {
        notes.filter { $0.hasSuffix("pasted") }.compactMap {
            Double($0.split(separator: " ")[0])
        }
    }

    func wait(_ what: String, _ limit: Double = 60) {
        let end = Date().addingTimeInterval(limit)
        while Date() < end {
            if notes.contains(where: { $0.contains(what) }) { return }
            rest(0.05)
        }
        say("\(name): never saw \(what)")
    }

    func launch(_ arguments: [String], sampling: Bool = true, until: String = "store ready") {
        try? FileManager.default.removeItem(at: root.appending(path: "bench.txt"))
        let sampler = Process()
        if sampling {
            sampler.executableURL = URL(filePath: "/usr/bin/sample")
            sampler.arguments = [
                "Awaaz E2E", "4", "1", "-wait", "-mayDie", "-file",
                out.appending(path: "\(name)-launch.sample.txt").path,
            ]
            sampler.standardOutput = FileHandle.nullDevice
            sampler.standardError = FileHandle.nullDevice
            do { try sampler.run() } catch { say("no sampler: \(error)") }
            rest(1)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments =
            [
                "--e2e", root.path, "--e2e-appearance", "light", "--e2e-hold-to-talk",
                "--e2e-meeting", "-ApplePersistenceIgnoreState", "YES",
            ] + arguments
        let asked = CACurrentMediaTime() * 1000
        var launched = false
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { app, error in
            let started = app?.processIdentifier ?? 0
            let failed = error.map { "\($0)" }
            DispatchQueue.main.async {
                if let failed { say("launch failed \(failed)") }
                self.pid = started
                launched = true
            }
        }
        while !launched { rest(0.02) }
        wait(until, 600)
        rest(0.3)
        let steps = notes.compactMap { line -> String? in
            let parts = line.split(separator: " ", maxSplits: 1)
            guard let at = Double(parts[0]), parts.count > 1 else { return nil }
            return "\(parts[1]) \(Int(at - asked))"
        }
        say("\(name) launch ms\(sampling ? ", sampled" : ""): \(steps.joined(separator: "; "))")
        if sampling { sampler.waitUntilExit() }
    }

    func mark(_ label: String) -> [String: Double] {
        let found = "mark \(label) "
        send("mark \(label)")
        wait(found, 20)
        guard let line = notes.last(where: { $0.contains(found) }) else { return [:] }
        var values: [String: Double] = ["at": Double(line.split(separator: " ")[0]) ?? 0]
        for part in line.split(separator: " ") {
            let pair = part.split(separator: "=")
            if pair.count == 2 { values[String(pair[0])] = Double(pair[1]) }
        }
        return values
    }

    func phase(_ label: String, seconds: Double, sampling: Double = 5) {
        count += 1
        let server = serverCPU()
        let before = mark("b\(count)")
        rest(seconds)
        let after = mark("e\(count)")
        let served = serverCPU() - server
        func delta(_ key: String) -> Double { (after[key] ?? 0) - (before[key] ?? 0) }
        let wall = max(delta("at") / 1000, 0.001)
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        say(
            "\(name) | \(label) | \(Int(wall)) s: main \(number(delta("main") / wall)) ms/s, "
                + "process \(number(delta("cpu") / wall)) ms/s, "
                + "main turns \(number(delta("turns") / wall))/s, "
                + "wakeups \(number(delta("wakes") / wall))/s, "
                + "idle wakes \(number(delta("idlewakes") / wall))/s, "
                + "\(number(delta("instr") / wall / 1e6)) M instructions/s, "
                + "WindowServer \(number(served * 1000 / wall)) ms/s, "
                + "footprint \(Int((after["foot"] ?? 0) / 1_048_576)) MB, "
                + "written \(number(delta("written") / wall / 1024)) KB/s, "
                + "lines +\(Int(delta("lines")))")
        send("windows \(count)")
        if sampling > 0 { sample(label, sampling) }
    }

    func sample(_ label: String, _ seconds: Double) {
        let slug = label.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        let file = "\(out.path)/\(name)-\(slug).sample.txt"
        shell("/usr/bin/sample \(pid) \(Int(seconds)) 1 -mayDie -file '\(file)'")
    }

    func quit() {
        kill(pid, SIGTERM)
        for _ in 0..<100 where kill(pid, 0) == 0 { rest(0.05) }
        if kill(pid, 0) == 0 { kill(pid, SIGKILL) }
        rest(0.5)
        let kept = out.appending(path: "\(name)-notes.txt")
        try? FileManager.default.removeItem(at: kept)
        try? FileManager.default.copyItem(at: root.appending(path: "bench.txt"), to: kept)
    }

    func releases(_ label: String, _ holds: [Double]) {
        var waits: [String] = []
        for hold in holds {
            let seen = pastes.count
            key(true)
            rest(hold)
            let released = CACurrentMediaTime() * 1000
            key(false)
            let end = Date().addingTimeInterval(30)
            while pastes.count == seen, Date() < end { rest(0.01) }
            guard pastes.count > seen, let at = pastes.last else {
                waits.append("none")
                continue
            }
            waits.append(String(Int(at - released)))
            rest(2.5)
        }
        say("\(name) | \(label): release to paste ms \(waits.joined(separator: ", "))")
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.finishLaunching()
let screen = NSScreen.main!
say(
    "screen \(screen.frame.size) at \(screen.maximumFramesPerSecond) Hz, scale \(screen.backingScaleFactor)"
)
let cover = NSWindow(
    contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
cover.backgroundColor = .gray
cover.isOpaque = true

func covered(_ on: Bool) {
    if on { cover.orderFrontRegardless() } else { cover.orderOut(nil) }
    rest(1)
}

let pages = ["today", "takes", "meetings", "dictionary", "privacy", "settings"]

func light(_ run: Run) {
    rest(3)
    run.phase("idle, no window", seconds: 60, sampling: 3)
    key(true)
    rest(2)
    run.phase("take, words coming", seconds: 6)
    rest(8)
    run.phase("take, quiet, pill still up", seconds: 6)
    key(false)
    rest(2)
    run.phase("idle after a take", seconds: 6, sampling: 3)
    run.releases("takes on fake speech", [1, 1, 1, 1, 1])
    for page in pages {
        send("page \(page)")
        rest(2)
        run.phase("idle, window on \(page)", seconds: 4, sampling: 0)
    }
    send("page today")
    rest(1)
    key(true)
    rest(2)
    run.phase("take, window on today", seconds: 6)
    covered(true)
    run.phase("take, window covered", seconds: 6, sampling: 3)
    covered(false)
    send("close")
    rest(1)
    run.phase("take, window closed", seconds: 6, sampling: 3)
    key(false)
    rest(2)
    run.phase("idle, window closed", seconds: 6, sampling: 3)
}

func meeting(_ run: Run, pages: [String]) {
    send("record")
    rest(5)
    run.phase("meeting, no window", seconds: 12)
    send("panel")
    rest(2)
    run.phase("meeting, panel shown", seconds: 12)
    send("panel")
    rest(1)
    run.phase("meeting, panel closed again", seconds: 9, sampling: 0)
    for page in pages {
        send("page \(page)")
        rest(2)
        run.phase("meeting, window on \(page)", seconds: 9, sampling: 4)
    }
    send("page meetings")
    covered(true)
    run.phase("meeting, window covered on meetings", seconds: 9, sampling: 4)
    covered(false)
    send("hide")
    rest(1)
    run.phase("meeting, app hidden on meetings", seconds: 9, sampling: 4)
    send("unhide")
    send("close")
    rest(1)
    run.phase("meeting, window closed", seconds: 9, sampling: 0)
    send("stop")
    run.phase("just after the meeting", seconds: 4, sampling: 0)
    run.phase("idle after the meeting", seconds: 8, sampling: 2)
}

func profile() {
    let small = Run("small")
    small.launch(["--e2e-paced"])
    small.quit()
    for _ in 0..<3 {
        small.launch(["--e2e-paced"], sampling: false)
        small.quit()
    }
    small.launch(["--e2e-paced"], sampling: false)
    light(small)
    meeting(small, pages: pages)
    small.quit()

    let heavy = Run("heavy")
    heavy.launch(["--e2e-paced", "--e2e-heavy", "6000,100,500"], sampling: false)
    heavy.quit()
    heavy.launch(["--e2e-paced"])
    heavy.quit()
    for _ in 0..<2 {
        heavy.launch(["--e2e-paced"], sampling: false)
        heavy.quit()
    }
    heavy.launch(["--e2e-paced"], sampling: false)
    rest(3)
    heavy.phase("idle, no window", seconds: 6, sampling: 0)
    heavy.releases("takes on fake speech", [1, 1, 1, 1, 1])
    for page in ["today", "takes"] {
        send("page \(page)")
        rest(2)
        key(true)
        rest(2)
        heavy.phase("take, window on \(page)", seconds: 5, sampling: 3)
        key(false)
        heavy.phase("release, window on \(page)", seconds: 3, sampling: 0)
        heavy.releases("takes, window on \(page)", [1, 1, 1])
    }
    send("close")
    rest(1)
    meeting(heavy, pages: ["meetings"])
    heavy.quit()

    if environment["BENCH_REAL"] == "1" {
        let real = Run("real")
        real.launch(["--e2e-real", "--e2e-speech", speech], sampling: false, until: "model ready")
        rest(2)
        real.quit()
        real.launch(["--e2e-real", "--e2e-speech", speech], until: "model ready")
        rest(2)
        real.phase("idle, no window", seconds: 6, sampling: 0)
        real.releases("takes on the real model", [3, 3, 3, 3, 3])
        key(true)
        rest(3)
        real.phase("take, real words", seconds: 12, sampling: 6)
        key(false)
        rest(4)
        send("record")
        rest(6)
        real.phase("meeting, no window", seconds: 20, sampling: 8)
        send("stop")
        rest(4)
        real.phase("idle after the meeting", seconds: 6, sampling: 0)
        real.quit()
    }
}

func compare(_ run: Run, _ state: String, _ modes: [String], words: [Int], talking: Bool) {
    let kinds =
        words.map { ("words \($0)", "\($0) words still") }
        + (talking ? [("talk 25", "words coming")] : [])
    for (script, name) in kinds {
        send("fix none")
        send(script)
        key(true)
        rest(4)
        var seen: [String: [[Double]]] = [:]
        for round in 0..<3 {
            for mode in round % 2 == 0 ? modes : modes.reversed() {
                send("fix \(mode)")
                rest(0.8)
                run.count += 1
                let server = serverCPU()
                let before = run.mark("b\(run.count)")
                rest(4)
                let after = run.mark("e\(run.count)")
                let served = serverCPU() - server
                let wall = max(((after["at"] ?? 0) - (before["at"] ?? 0)) / 1000, 0.001)
                func rate(_ key: String) -> Double {
                    ((after[key] ?? 0) - (before[key] ?? 0)) / wall
                }
                seen[mode, default: []].append(
                    [rate("main"), rate("cpu"), rate("turns"), served * 1000 / wall])
            }
        }
        for mode in modes {
            let rows = seen[mode] ?? []
            func shown(_ column: Int) -> String {
                let values = rows.map { $0[column] }.sorted()
                return "\(Int(values[values.count / 2])) (worst \(Int(values.last ?? 0)))"
            }
            say(
                "compare | \(state) | \(name) | \(mode) | main \(shown(0)) ms/s, "
                    + "process \(shown(1)) ms/s, turns \(shown(2))/s, WindowServer \(shown(3)) ms/s"
            )
        }
        if state == "window never opened" {
            for mode in modes {
                send("fix \(mode)")
                rest(1.5)
                let slug = "\(script)-\(mode)".replacingOccurrences(of: " ", with: "-")
                shell("/usr/sbin/screencapture -x '\(out.path)/pill-\(slug).png'")
                for frame in 1...3 where script == "talk 25" {
                    shell("/usr/sbin/screencapture -x '\(out.path)/pill-\(slug)-\(frame).png'")
                }
            }
        }
        if script == "words 25" {
            for mode in modes {
                send("fix \(mode)")
                rest(1)
                run.sample("\(state) \(mode)", 3)
            }
        }
        key(false)
        rest(3)
    }
    send("fix none")
}

func stroke(_ kinds: [String]) {
    let now = ProcessInfo.processInfo.systemUptime
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("\(bundleID).keys"), object: nil,
        userInfo: ["keys": kinds, "times": kinds.map { _ in now }], deliverImmediately: true)
}

typealias Heap = [String: (count: Int, bytes: Int)]

func heap(_ pid: pid_t, _ label: String) -> Heap {
    let text = shell(
        "sudo -n /usr/bin/heap \(pid) 2>&1 | tee '\(out.path)/growth-heap-\(label).txt'")
    var found: Heap = [:]
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 4, let count = Int(parts[0]), let bytes = Int(parts[1]),
            Double(parts[2]) != nil
        else { continue }
        let name = parts[3...].joined(separator: " ")
        found[name] = ((found[name]?.count ?? 0) + count, (found[name]?.bytes ?? 0) + bytes)
    }
    if found.isEmpty { say("heap gave nothing: \(text.prefix(300))") }
    return found
}

func compareHeaps(_ run: Run, _ early: Heap, _ label: String) {
    var grown: [(name: String, count: Int, bytes: Int)] = []
    for (name, value) in heap(run.pid, label) {
        let count = value.count - (early[name]?.count ?? 0)
        let bytes = value.bytes - (early[name]?.bytes ?? 0)
        if count > 20 || bytes > 20_000 { grown.append((name, count, bytes)) }
    }
    for row in grown.sorted(by: { $0.bytes > $1.bytes }).prefix(30) {
        say("growth heap 100 to \(label): +\(row.count) blocks, +\(row.bytes) bytes, \(row.name)")
    }
    shell("vmmap -summary \(run.pid) > '\(out.path)/growth-vmmap-\(label).txt' 2>&1")
}

func growth() {
    let run = Run("growth")
    run.launch(["--e2e-paced", "--e2e-heavy", "300,3,100"], sampling: false)
    run.quit()
    run.launch(["--e2e-paced"], sampling: false)
    rest(5)
    send("words 8")
    let began = Date()
    let limit = (Double(environment["BENCH_MINUTES"] ?? "") ?? 40) * 60
    var before = run.mark("start")
    var early: Heap = [:]
    var releases: [Double] = []
    var missed = 0
    var pasted = 0
    var overlapped: Int?
    let calls = Process()
    for index in 1...5000 {
        if index == 211 {
            calls.executableURL = URL(filePath: "/bin/bash")
            calls.arguments = [
                "-c",
                "sudo -n /usr/bin/fs_usage -w -t 15 -f filesys \(run.pid) > '\(out.path)/growth-files.txt' 2>&1",
            ]
            do { try calls.run() } catch { say("no fs_usage: \(error)") }
        }
        let seen = overlapped.map { $0 + 1 } ?? run.pastes.count
        overlapped = nil
        key(true)
        rest(0.35)
        if index % 10 == 3 {
            stroke(["escape"])
            rest(0.05)
            key(false)
            rest(0.1)
        } else {
            let released = CACurrentMediaTime() * 1000
            key(false)
            if index % 10 == 6 {
                rest(0.02)
                overlapped = seen
                continue
            }
            let end = Date().addingTimeInterval(10)
            while run.pastes.count == seen, Date() < end { rest(0.005) }
            let pastes = run.pastes
            if pastes.count > seen, let at = pastes.last {
                releases.append(at - released)
                pasted += 1
            } else {
                missed += 1
                if missed < 6 { say("growth app take \(index) pasted nothing") }
            }
            rest(0.1)
        }
        if index % 300 == 150 {
            send("record")
            rest(4)
            send("stop")
            rest(3)
        }
        guard index % 100 == 0 else { continue }
        let ended = run.mark("t\(index)")
        let written = ((ended["written"] ?? 0) - (before["written"] ?? 0)) / 100 / 1024
        send("trim")
        run.wait("trimmed")
        rest(6)
        let now = run.mark("g\(index)")
        func per(_ name: String) -> String {
            String(format: "%.1f", ((now[name] ?? 0) - (before[name] ?? 0)) / 100)
        }
        let sorted = releases.sorted()
        let middle = sorted.isEmpty ? -1 : Int(sorted[sorted.count / 2])
        let late = sorted.isEmpty ? -1 : Int(sorted[sorted.count * 95 / 100])
        func counted(_ command: String) -> String {
            shell(command).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let threads = counted("ps -M \(run.pid) | tail -n +2 | wc -l")
        let files = counted("lsof -p \(run.pid) 2>/dev/null | wc -l")
        let foot = String(format: "%.1f", (now["foot"] ?? 0) / 1_048_576)
        say(
            "growth app takes \(index) | per take main \(per("main")) ms, process \(per("cpu")) ms | "
                + "release to paste \(middle) ms, p95 \(late) | footprint \(foot) MB | "
                + "threads \(threads), open files \(files) | no paste \(missed) | "
                + "written per take \(Int(written)) KB")
        releases = []
        let over = Date().timeIntervalSince(began) > limit
        if index == 100 { early = heap(run.pid, "100") }
        if index == 1000 || index == 2000 { compareHeaps(run, early, "\(index)") }
        if index == 5000 || over { compareHeaps(run, early, "end") }
        try? FileManager.default.removeItem(at: run.root.appending(path: "bench.txt"))
        before = run.mark("h\(index)")
        if over {
            say("growth app stopped at \(index) takes, out of time")
            break
        }
    }
    say("growth app pasted \(pasted), missed \(missed)")
    send("windows end")
    rest(1)
    say(run.notes.last ?? "")
    shell("sudo -n /usr/bin/leaks \(run.pid) > '\(out.path)/growth-leaks.txt' 2>&1")
    say(shell("grep 'leaks for' '\(out.path)/growth-leaks.txt'"))
    run.phase("idle after every take", seconds: 20, sampling: 3)
    run.quit()
}

func diskWritten(_ pid: pid_t) -> Double {
    var info = rusage_info_v4()
    let read = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
        }
    }
    return read == 0 ? Double(info.ri_diskio_byteswritten) / 1024 : 0
}

struct Pressed {
    let index: Int
    let at: Double
    let released: Double
    let written: Double
    var pasted: Double?
    var escaped = false
}

let cache = "$HOME/Library/Caches/\(bundleID)"

func timed(_ line: String) -> (at: Double, text: String)? {
    let parts = line.split(separator: " ", maxSplits: 1)
    guard parts.count == 2, let at = Double(parts[0]) else { return nil }
    return (at, String(parts[1]))
}

func firstTakes(
    _ name: String, store: String, arguments: [String] = ["--e2e-paced"], count: Int,
    human: Bool = false, setUp: (() -> Void)? = nil
) {
    let run = Run(store)
    let slug = name.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
    let trace = "\(out.path)/\(slug)-files.txt"
    let stamp = "\(out.path)/stamp"
    shell("touch '\(stamp)'; sleep 1")
    let tracer = Process()
    tracer.executableURL = URL(filePath: "/bin/bash")
    tracer.arguments = [
        "-c",
        "sudo -n /usr/bin/fs_usage -w -f filesys -f diskio 2>/dev/null | grep --line-buffered -iE 'Awaaz E2E|ane|espresso|coreml|mlcompute' | grep --line-buffered -E 'WrData|WrMeta|PgOut|sync|FULLFSYNC' > '\(trace)'",
    ]
    do { try tracer.run() } catch { say("no tracer \(error)") }
    rest(2)
    let asked = CACurrentMediaTime() * 1000
    run.launch(arguments, sampling: false)
    let ready = CACurrentMediaTime() * 1000
    rest(human ? 2 : 5)
    send("words 8")
    setUp?()
    rest(1)
    let opening = diskWritten(run.pid)
    var takes: [Pressed] = []
    for index in 1...count {
        let written = diskWritten(run.pid)
        let seen = run.pastes.count
        let at = CACurrentMediaTime() * 1000
        key(true)
        rest(human ? 2 : 0.35)
        if !human, index % 10 == 3 {
            stroke(["escape"])
            rest(0.05)
            key(false)
            rest(0.1)
            takes.append(
                Pressed(index: index, at: at, released: at, written: written, escaped: true))
            continue
        }
        let released = CACurrentMediaTime() * 1000
        key(false)
        takes.append(Pressed(index: index, at: at, released: released, written: written))
        if !human, index % 10 == 6 {
            rest(0.02)
            continue
        }
        let end = Date().addingTimeInterval(human ? 3 : 10)
        while run.pastes.count == seen, Date() < end { rest(0.005) }
        rest(human ? 3 : 0.1)
    }
    rest(2)
    let closing = diskWritten(run.pid)
    let last = CACurrentMediaTime() * 1000
    let hasModel = run.notes.contains { $0.contains("model preparing") }
    if hasModel { run.wait("model ready", 240) }
    rest(3)
    let settled = diskWritten(run.pid)
    let notes = run.notes.compactMap(timed)
    let pastes = notes.filter { $0.text == "pasted" }.map(\.at)
    var used = 0
    for index in takes.indices where !takes[index].escaped {
        let until = index + 1 < takes.count ? takes[index + 1].released : .infinity
        while used < pastes.count, pastes[used] < takes[index].released { used += 1 }
        if used < pastes.count, pastes[used] < until {
            takes[index].pasted = pastes[used]
            used += 1
        }
    }
    func bytes(_ from: Int, _ to: Int) -> Int {
        guard from <= takes.count else { return 0 }
        let end = to < takes.count ? takes[to].written : closing
        return Int(end - takes[from - 1].written)
    }
    let kept = takes.filter { !$0.escaped }
    let waits = kept.compactMap { take in take.pasted.map { $0 - take.released } }.sorted()
    let none = kept.filter { $0.pasted == nil }.map { "\($0.index)" }
    let model = notes.filter { $0.text.hasPrefix("model") }.map {
        "\($0.text.prefix(40)) \(Int($0.at - asked)) ms"
    }.joined(separator: ", ")
    let middle = waits.isEmpty ? -1 : Int(waits[waits.count / 2])
    let slow = waits.isEmpty ? -1 : Int(waits[waits.count * 95 / 100])
    say(
        "first | \(name) | KB written: launch to first press \(Int(opening)), take 1 \(bytes(1, 1)), "
            + "takes 2-10 \(bytes(2, 10)), takes 11-\(count) \(bytes(11, count)) "
            + "(\(bytes(11, count) / max(count - 10, 1)) each), after the last take \(Int(settled - closing))"
    )
    say(
        "first | \(name) | release to paste median \(middle), p95 \(slow), worst \(Int(waits.last ?? -1)) ms | "
            + "pasted \(waits.count) of \(kept.count), nothing from takes [\(none.joined(separator: " "))]"
    )
    say(
        "first | \(name) | after launch: store ready \(Int(ready - asked)) ms, "
            + "first press \(Int(takes[0].at - asked)), last take over \(Int(last - asked)) | "
            + (model.isEmpty ? "no model" : model))
    let odd = kept.filter { take in
        guard let pasted = take.pasted else { return true }
        return pasted - take.released > 200
    }
    let listed = odd.map { take in
        let wait = take.pasted.map { "\(Int($0 - take.released))" } ?? "none"
        return "\(take.index)@\(Int(take.at - asked))ms=\(wait)"
    }
    say("first | \(name) | slow or empty: \(listed.joined(separator: " "))")
    for take in odd.prefix(6) {
        let until = max(take.released, take.pasted ?? 0) + 1200
        let lines = notes.filter { $0.at >= take.at - 30 && $0.at <= until }
        let shown = lines.prefix(34).map { "\(Int($0.at - take.at)) \($0.text)" }
        say("timeline | \(name) | take \(take.index): \(shown.joined(separator: "; "))")
    }
    let late = notes.filter { $0.text.hasPrefix("main answered") }
    let stalls = late.prefix(12).map {
        "\(Int($0.at - asked)): \($0.text.split(separator: " ")[2])"
    }
    say(
        "first | \(name) | main thread late over 100 ms \(late.count) times: "
            + stalls.joined(separator: ", "))
    run.quit()
    try? FileManager.default.copyItem(
        at: run.root.appending(path: "bench.txt"), to: out.appending(path: "\(slug)-notes.txt"))
    shell("sudo -n pkill -INT fs_usage")
    tracer.waitUntilExit()
    say(shell("python3 -I bench/writes.py '\(trace)' '\(name)'"))
    let big = shell(
        "sudo -n find \"$HOME/Library\" /Library/Caches /private/var/db /private/var/folders '\(run.root.path)' -newer '\(stamp)' -type f -size +2M -exec stat -f '%z %N' {} + 2>/dev/null | sort -rn | head -12"
    )
    for line in big.split(separator: "\n") { say("big file | \(name) | \(line)") }
    shell("gzip -f '\(trace)'")
}

func seed(_ store: String, takes: Int) {
    let run = Run(store)
    run.launch(["--e2e-paced", "--e2e-heavy", "\(takes),0,0"], sampling: false)
    run.quit()
}

func clearCache() {
    say(shell("du -sh \(cache) 2>&1; ls \(cache) 2>&1 | head"))
    shell("rm -rf \(cache)")
}

func firstLeg(_ leg: String) {
    switch leg {
    case "paced":
        firstTakes("model, first launch on machine, fast", store: "a", count: 100)
        firstTakes("model, second launch, fast", store: "b", count: 100)
        clearCache()
        firstTakes("model, cache deleted, fast", store: "c", count: 100)
        clearCache()
        let cut = Run("d")
        cut.launch(["--e2e-paced"], sampling: false)
        cut.quit()
        firstTakes("model, cache deleted, launch cut short, fast", store: "d", count: 100)
        let moved = out.appending(path: "moved")
        shell("mkdir -p '\(moved.path)'; cp -R '\(bundle.path)' '\(moved.path)/'")
        bundle = moved.appending(path: bundle.lastPathComponent)
        firstTakes("model, same app at a new path, fast", store: "e", count: 40)
    case "human":
        let real = ["--e2e-real", "--e2e-speech", speech]
        firstTakes(
            "real model, first launch on machine, human", store: "a", arguments: real, count: 40,
            human: true)
        firstTakes(
            "real model, second launch, human", store: "b", arguments: real, count: 15, human: true)
        clearCache()
        firstTakes("bench recognizer, cache deleted, human", store: "c", count: 100, human: true)
    default:
        firstTakes("no model, new store, fast", store: "a", count: 100)
        firstTakes(
            "no model, new store, no recording, fast", store: "b", count: 100,
            setUp: { send("audio off") })
        firstTakes(
            "no model, new store, window open, fast", store: "c", count: 100,
            setUp: { send("page today") })
        seed("d", takes: 1500)
        firstTakes("no model, 1500 stored, fast", store: "d", count: 100)
        seed("e", takes: 40000)
        firstTakes("no model, 40000 stored, fast", store: "e", count: 100)
    }
}

if environment["BENCH_STAGE"] == "first" {
    firstLeg(environment["BENCH_LEG"] ?? "")
} else if environment["BENCH_STAGE"] == "growth" {
    growth()
} else if environment["BENCH_STAGE"] == "compare" {
    let run = Run("compare")
    run.launch(["--e2e-paced"], sampling: false)
    run.quit()
    run.launch(["--e2e-paced"], sampling: false)
    rest(25)
    compare(
        run, "window never opened", ["none", "still", "still+layer"], words: [25, 150, 750],
        talking: true)
    send("page today")
    rest(2)
    compare(run, "window open", ["none", "still+layer"], words: [25], talking: false)
    send("close")
    rest(2)
    compare(
        run, "window closed", ["none", "still+hidden", "still+layer", "still+hidden+layer"],
        words: [25, 150, 750], talking: true)
    run.quit()
} else {
    profile()
}
say("done")
