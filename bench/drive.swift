import AppKit
import Darwin

setvbuf(stdout, nil, _IOLBF, 0)
let bundleID = "com.razah.awaaz.e2e.dev"
let environment = ProcessInfo.processInfo.environment
let bundle = URL(filePath: environment["BENCH_APP"]!)
let out = URL(filePath: environment["BENCH_OUT"]!)
let speech = environment["BENCH_SPEECH"] ?? ""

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
        let parts: [String] = [
            "\(name) | \(label) | \(Int(wall)) s: main \(number(delta("main") / wall)) ms/s, ",
            "process \(number(delta("cpu") / wall)) ms/s, ",
            "main turns \(number(delta("turns") / wall))/s, ",
            "wakeups \(number(delta("wakes") / wall))/s, ",
            "idle wakes \(number(delta("idlewakes") / wall))/s, ",
            "\(number(delta("instr") / wall / 1e6)) M instructions/s, ",
            "WindowServer \(number(served * 1000 / wall)) ms/s, ",
            "footprint \(Int((after["foot"] ?? 0) / 1_048_576)) MB, ",
            "written \(number(delta("written") / wall / 1024)) KB/s, ",
            "lines +\(Int(delta("lines"))), ",
            "main per line \(number(delta("main") / max(delta("lines"), 1))) ms, ",
            "longest main turn \(number(after["worst"] ?? 0)) ms, ",
            "over a frame \(Int(after["long"] ?? 0)), rows \(Int(after["rows"] ?? 0)), ",
            "speakers kept +\(Int(delta("kept")))",
        ]
        say(parts.joined())
        send("windows \(count)")
        if sampling > 0 { sample(label, sampling) }
    }

    func act(_ label: String, _ commands: [String], seconds: Double = 2) {
        count += 1
        let server = serverCPU()
        let before = mark("b\(count)")
        for command in commands { send(command) }
        rest(seconds)
        let after = mark("e\(count)")
        func delta(_ key: String) -> Double { (after[key] ?? 0) - (before[key] ?? 0) }
        let parts: [String] = [
            "\(name) | act: \(label) | main \(Int(delta("main"))) ms, process ",
            "\(Int(delta("cpu"))) ms, WindowServer \(Int((serverCPU() - server) * 1000)) ms, ",
            "longest main turn \(Int(after["worst"] ?? 0)) ms, ",
            "over a frame \(Int(after["long"] ?? 0)), lines +\(Int(delta("lines"))), ",
            "rows \(Int(after["rows"] ?? 0)), footprint \(Int((after["foot"] ?? 0) / 1_048_576)) MB",
        ]
        say(parts.joined())
    }

    func shot(_ label: String) {
        let slug = label.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        shell("/usr/sbin/screencapture -x '\(out.path)/\(name)-\(slug).png'")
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

func call(_ run: Run, age: Double, meet: Bool) {
    let deep = age == 10_800
    let sampling = deep ? 5.0 : 0
    rest(3)
    run.phase("idle, no call", seconds: 5, sampling: 0)
    send("record")
    rest(2)
    send("fill \(meet ? "meet" : "none")")
    run.wait("filled", 300)
    rest(4)
    run.phase("menu bar only", seconds: 12, sampling: sampling)
    run.act("open the panel", ["panel"])
    run.phase("panel open, following", seconds: 12, sampling: sampling)
    run.shot("panel")
    run.act("scroll the panel up", ["scrollup"])
    run.phase("panel open, scrolled up", seconds: 12, sampling: sampling)
    run.act("close the panel", ["panel"])
    run.phase("panel closed again", seconds: 9, sampling: 0)
    key(true)
    rest(1)
    run.phase("dictating, no window", seconds: 6, sampling: sampling)
    key(false)
    rest(3)
    run.act("open today", ["page today"], seconds: 3)
    run.phase("window on today", seconds: 12, sampling: sampling)
    run.act("open Meetings", ["page meetings"], seconds: 3)
    run.phase("window on Meetings", seconds: 12, sampling: sampling)
    run.act("open this call's page", ["call"], seconds: 3)
    run.phase("window on this call", seconds: 12, sampling: sampling)
    run.shot("call")
    covered(true)
    run.phase("window on this call, covered", seconds: 9, sampling: 0)
    covered(false)
    key(true)
    rest(1)
    run.phase("dictating, window on this call", seconds: 6, sampling: sampling)
    key(false)
    rest(3)
    run.act("away to today", ["page today"], seconds: 3)
    run.phase("window on today after this call", seconds: 9, sampling: 0)
    run.act("back to this call", ["page meetings"], seconds: 3)
    run.act("close the window", ["close"])
    run.phase("window closed after this call", seconds: 9, sampling: sampling)
    run.act("stop", ["stop"], seconds: 6)
    run.phase("idle after the call", seconds: 6, sampling: 0)
}

if environment["BENCH_STAGE"] == "call" {
    let meet = environment["BENCH_PART"] != "native"
    let flags = ["--e2e-paced"] + (meet ? ["--e2e-ask-call"] : [])
    let ages = (environment["BENCH_AGES"] ?? "60,3600,10800,21600").split(separator: ",")
        .compactMap { Double($0) }
    for age in ages {
        let run = Run("age-\(Int(age))")
        run.launch(flags + ["--e2e-heavy", "1500,60,200"], sampling: false)
        run.quit()
        run.launch(flags + ["--e2e-age", "\(Int(age))"], sampling: false)
        call(run, age: age, meet: meet)
        run.quit()
    }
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
