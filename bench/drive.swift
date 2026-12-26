import AppKit
import CoreAudio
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

    var hits: [String: Int] = [:]

    func mark(_ label: String, asks: Bool = true) -> [String: Double] {
        let found = "mark \(label) "
        if asks { send("mark \(label)") }
        wait(found, 20)
        guard let line = notes.last(where: { $0.contains(found) }) else { return [:] }
        var values: [String: Double] = ["at": Double(line.split(separator: " ")[0]) ?? 0]
        for part in line.split(separator: " ") {
            let pair = part.split(separator: "=")
            if pair.count == 2 { values[String(pair[0])] = Double(pair[1]) }
            if pair.count == 2, pair[0] == "hits" {
                hits = Dictionary(
                    pair[1].split(separator: ",").compactMap { one in
                        let parts = one.split(separator: ":")
                        guard parts.count == 2, let count = Int(parts[1]) else { return nil }
                        return (String(parts[0]), count)
                    }, uniquingKeysWith: +)
            }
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

extension Run {
    var shownHits: String {
        let all = hits.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        guard !all.isEmpty else { return "nothing worked out" }
        return all.prefix(14).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            + (all.count > 14 ? ", and \(all.count - 14) more kinds" : "")
    }

    @discardableResult
    func still(_ label: String, _ seconds: Double = 10, sampling: Bool = true) -> Double {
        count += 1
        let server = serverCPU()
        let before = mark("b\(count)")
        rest(seconds)
        let after = mark("e\(count)")
        let served = (serverCPU() - server) * 1000
        func delta(_ key: String) -> Double { (after[key] ?? 0) - (before[key] ?? 0) }
        let wall = max(delta("at") / 1000, 0.001)
        func rate(_ value: Double) -> String { String(format: "%.2f", value / wall) }
        say(
            "rest | \(name) | \(label) | \(Int(wall)) s: main \(rate(delta("main"))) ms/s, "
                + "process \(rate(delta("cpu"))) ms/s, WindowServer \(rate(served)) ms/s, "
                + "turns \(rate(delta("turns")))/s, wakeups \(rate(delta("wakes")))/s, "
                + "longest turn \(String(format: "%.1f", after["longest"] ?? 0)) ms, "
                + "footprint \(Int((after["foot"] ?? 0) / 1_048_576)) MB | \(shownHits)")
        send("windows \(label)")
        let busy = delta("main") / wall
        if sampling, busy > 3 { sample(label, 3) }
        return busy
    }

    func act(
        _ label: String, times: Int = 8, gap: Double = 0.7, sampling: Bool = false,
        _ work: (Int) -> Void
    ) {
        count += 1
        rest(0.5)
        let server = serverCPU()
        let before = mark("b\(count)")
        for index in 0..<times {
            work(index)
            rest(gap)
        }
        let after = mark("e\(count)")
        let served = (serverCPU() - server) * 1000
        func each(_ key: String) -> String {
            String(format: "%.1f", ((after[key] ?? 0) - (before[key] ?? 0)) / Double(times))
        }
        say(
            "act | \(name) | \(label) | \(times) times, each: main \(each("main")) ms, "
                + "process \(each("cpu")) ms, WindowServer "
                + "\(String(format: "%.1f", served / Double(times))) ms, longest turn "
                + "\(String(format: "%.1f", after["longest"] ?? 0)) ms | in all: \(shownHits)")
        guard sampling else { return }
        let sampler = Process()
        sampler.executableURL = URL(filePath: "/usr/bin/sample")
        sampler.arguments = [
            "\(pid)", "4", "1", "-mayDie", "-file",
            "\(out.path)/\(name)-\(slug(label)).sample.txt",
        ]
        sampler.standardOutput = FileHandle.nullDevice
        sampler.standardError = FileHandle.nullDevice
        do { try sampler.run() } catch { return say("no sampler: \(error)") }
        for index in 0..<6 {
            work(index)
            rest(0.6)
        }
        sampler.waitUntilExit()
    }

    func menu(_ label: String, _ seconds: Double) {
        let title = slug(label)
        send("menu \(seconds) \(title)")
        if seconds > 3 {
            let before = mark("\(title)-b", asks: false)
            wait("mark \(title)-e ", seconds + 5)
            let after = mark("\(title)-e", asks: false)
            let wall = max(((after["at"] ?? 0) - (before["at"] ?? 0)) / 1000, 0.001)
            let main = ((after["main"] ?? 0) - (before["main"] ?? 0)) / wall
            let process = ((after["cpu"] ?? 0) - (before["cpu"] ?? 0)) / wall
            let rates = String(format: "main %.2f ms/s, process %.2f ms/s", main, process)
            say("rest | \(name) | \(label) | \(Int(wall)) s: \(rates) | \(shownHits)")
        }
        wait("menu \(title) opened", seconds + 8)
        if let line = notes.last(where: { $0.contains("menu \(title) opened") }) {
            say("act | \(name) | \(label) | \(line)")
        }
    }

    func relay() {
        for line in notes {
            guard let at = line.range(of: "BENCH ") else { continue }
            say("\(name) | \(line[at.upperBound...])")
        }
    }
}

func slug(_ label: String) -> String {
    label.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
}

let tabs = ["general", "keys", "microphone", "models", "dictionary", "meetings", "history"]

func surfaces(_ run: Run, _ list: [(name: String, show: () -> Void)]) {
    for (name, show) in list {
        show()
        send("front")
        rest(2)
        run.still("\(name), in front")
        shell("/usr/sbin/screencapture -x '\(out.path)/\(run.name)-\(slug(name)).png'")
        covered(true)
        run.still("\(name), behind a window")
        covered(false)
        send("mini")
        rest(2)
        run.still("\(name), minimized")
        send("unmini")
        rest(1)
        send("close")
        rest(2)
        run.still("\(name), closed after being open")
    }
}

func move(_ x: Double, _ y: Double) {
    let point = CGPoint(x: x, y: y)
    CGWarpMouseCursorPosition(point)
    CGEvent(
        mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point,
        mouseButton: .left)?.post(tap: .cghidEventTap)
}

func hover(_ run: Run, _ label: String) {
    run.act("\(label), pointer over 20 places", times: 20, gap: 0.15) { index in
        move(420, 260 + Double(index) * 18)
    }
    move(5, 760)
}

func typing(_ run: Run, _ label: String, _ command: String, _ word: String) {
    run.act("\(label), typing \"\(word)\"", times: word.count, gap: 0.5) { index in
        send("\(command) \(word.prefix(index + 1))")
    }
    send(command)
    rest(1)
}

func switchApps(_ index: Int) {
    shell("open -b \(index % 2 == 0 ? "com.apple.TextEdit" : "com.apple.finder")")
}

func lastTake(_ run: Run) {
    send("summary")
    run.wait("summarised", 300)
    for words in [30, 150, 600, 1500] {
        send("long \(words)")
        run.wait("long \(words) stored")
        rest(4)
        run.act(
            "switching apps, last take of \(words) words", times: 12, sampling: words == 1500,
            switchApps)
        run.act("pausing and resuming, last take of \(words) words", times: 6) { _ in
            send("toggle pause")
        }
        run.act("changing a setting, last take of \(words) words", times: 6) { _ in
            send("toggle fixes")
        }
        run.menu("menu, last take of \(words) words", 2)
        run.menu("menu again, last take of \(words) words", 2)
        run.act("storing a take of \(words) words", times: 3, gap: 4) { _ in
            send("long \(words)")
        }
        send("words \(words)")
        run.act("a whole take of \(words) words", times: 3, gap: 4) { _ in
            key(true)
            rest(1)
            key(false)
        }
    }
}

func background(_ run: Run) {
    run.still("menu bar item, minute", 62)
    send("keys 10000")
    run.wait("keyed")
    send("audio")
    run.wait("heard audio")
    run.act("switching apps", times: 12, switchApps)
    run.act("sleep and wake", times: 4) { _ in send("sleep") }
    run.act("another app starts and quits", times: 6, gap: 2) { index in
        if index % 2 == 0 {
            shell("open -g -b com.apple.calculator")
        } else {
            NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.calculator"
            ).first?.terminate()
        }
    }
    run.act("a sound device comes and goes", times: 6, gap: 1.5) { index in
        if index % 2 == 0 {
            var made = AudioObjectID(0)
            let status = AudioHardwareCreateAggregateDevice(
                [
                    kAudioAggregateDeviceNameKey: "Bench device",
                    kAudioAggregateDeviceUIDKey: "bench.device",
                ] as CFDictionary, &made)
            device = made
            if status != 0 { say("no device: \(status)") }
        } else {
            AudioHardwareDestroyAggregateDevice(device)
        }
    }
    listener(26)
    rest(3)
    run.still("another program on the microphone", 20)
    rest(5)
    run.act("a program takes and leaves the microphone", times: 3, gap: 5) { _ in listener(2) }
}

func listener(_ seconds: Int) {
    let next = Process()
    next.executableURL = URL(filePath: CommandLine.arguments[0])
    next.arguments = ["--record", "\(seconds)"]
    do { try next.run() } catch { say("no recorder: \(error)") }
}

var device = AudioObjectID(0)

func record(_ seconds: Double) -> Never {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var input = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &input)
    var io: AudioDeviceIOProcID?
    let made = AudioDeviceCreateIOProcIDWithBlock(&io, input, nil) { _, _, _, _, _ in }
    let started = AudioDeviceStart(input, io)
    say("recorder on input \(input): made \(made), started \(started)")
    Thread.sleep(forTimeInterval: seconds)
    exit(0)
}

let sizes = ["--e2e-paced", "--e2e-calendar", "granted", "--e2e-calendar-size", "12,200"]

func seeded() -> Run {
    let heavy = Run("heavy")
    heavy.launch(sizes + ["--e2e-heavy", "6000,100,500"], sampling: false)
    heavy.quit()
    return heavy
}

func behind() {
    let heavy = seeded()
    heavy.launch(sizes + ["--e2e-live-watch"], sampling: false)
    rest(20)
    background(heavy)
    lastTake(heavy)
    heavy.relay()
    heavy.quit()
}

func surfacesAtRest() {
    let heavy = seeded()
    heavy.launch(sizes, sampling: false)
    rest(20)
    heavy.still("menu bar item only")
    heavy.menu("menu open", 12)
    heavy.menu("menu opened again", 2)
    surfaces(
        heavy,
        pages.map { page in (page, { send("page \(page)") }) }
            + [("a meeting", { send("meeting") })]
            + tabs.map { tab in
                (
                    "settings \(tab)",
                    {
                        send("tab \(tab)")
                        send("page settings")
                    }
                )
            })
    send("page today")
    send("front")
    rest(2)
    heavy.still("today in front, minute", 62)
    send("tab meetings")
    send("page settings")
    rest(2)
    heavy.still("settings meetings in front, minute", 62)
    heavy.quit()
}

func actions() {
    let heavy = seeded()
    heavy.launch(sizes, sampling: false)
    rest(10)
    send("page today")
    send("front")
    rest(2)
    heavy.act("switching pages", times: 12) { send("page \(pages[$0 % pages.count])") }
    heavy.act("switching settings tabs", times: 14) { index in
        if index == 0 { send("page settings") }
        send("tab \(tabs[index % tabs.count])")
    }
    for tab in tabs {
        send("tab \(tab)")
        rest(1)
        heavy.act(
            "a switch turned, settings \(tab) in front", times: 6, sampling: tab == "meetings"
        ) { _ in send("toggle fixes") }
    }
    send("tab meetings")
    heavy.act("a call rule changed, settings meetings", times: 6) { _ in send("toggle rule") }
    heavy.act("a calendar change, settings meetings", times: 6) { _ in send("calendar") }
    for page in pages {
        send("page \(page)")
        rest(1)
        hover(heavy, page)
        send("resize 40")
        heavy.wait("resized", 60)
        rest(3)
        heavy.act("a row clicked, \(page)", times: 6) { index in
            send("click 0.6 \(0.4 + Double(index % 3) * 0.12)")
        }
    }
    send("meeting")
    rest(1)
    typing(heavy, "a meeting", "mquery", "review")
    send("page takes")
    rest(1)
    typing(heavy, "takes", "tquery", "review")
    for entries in [100, 1000, 10_000] {
        send("page dictionary")
        send("dict \(entries)")
        heavy.wait("grown \(entries)", 300)
        rest(3)
        typing(heavy, "dictionary of \(entries)", "dquery", "word 12")
        hover(heavy, "dictionary of \(entries)")
        heavy.act(
            "a row clicked, dictionary of \(entries)", times: 6, sampling: entries > 1000
        ) { send("click 0.6 \(0.5 + Double($0 % 4) * 0.1)") }
        heavy.act(
            "a filter chosen, dictionary of \(entries)", times: 6, sampling: entries > 1000
        ) { send("dsort \($0 % 2 == 0 ? "words" : "all")") }
        send("resize 40")
        rest(6)
        heavy.act("page left and opened, dictionary of \(entries)", times: 6) {
            send("page \($0 % 2 == 0 ? "privacy" : "dictionary")")
        }
        heavy.still("dictionary of \(entries), in front")
        heavy.act("a setting changed, dictionary of \(entries)", times: 6) { _ in
            send("toggle fixes")
        }
    }
    send("close")
    rest(1)
    for demo in [
        "armed", "listening", "writing", "inserted", "clipboard", "nothing-heard", "error",
        "learned", "misfire",
    ] {
        send("demo \(demo)")
        rest(2)
        heavy.still("pill, \(demo)", 5, sampling: false)
        send("demo none")
        rest(1.5)
    }
    heavy.still("after every pill")
    send("saved")
    rest(1.5)
    heavy.still("card, call saved", 5)
    rest(4)
    heavy.still("after the saved card")
    heavy.relay()
    heavy.quit()
}

func firstLaunchAndCards() {
    let asks = Run("asks")
    asks.launch(["--e2e-paced", "--e2e-ask-call"], sampling: false)
    rest(4)
    asks.still("card, keep this call", 9)
    rest(6)
    asks.still("after the ask card")
    send("watchdog")
    rest(70)
    asks.still("menu bar item with the hang watchdog", 20)
    asks.quit()

    for step in 1...5 {
        let first = Run("first-\(step)")
        first.launch(["--e2e-paced", "--onboarding-step", "\(step)"], sampling: false)
        rest(8)
        send("onboarding")
        rest(3)
        shell("/usr/sbin/screencapture -x '\(out.path)/onboarding-\(step).png'")
        first.still("onboarding step \(step)")
        send("onboarded")
        rest(1)
        first.still("onboarding step \(step), closed")
        first.quit()
    }
}

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--record" {
    record(Double(CommandLine.arguments[2]) ?? 2)
}
say("may post events \(CGPreflightPostEventAccess())")
switch environment["BENCH_PART"] ?? "" {
case "background":
    behind()
    firstLaunchAndCards()
case "surfaces": surfacesAtRest()
default: actions()
}
say("done")
