import AppKit
import ApplicationServices
import AwaazAudio
import AwaazContext
import AwaazHotkey
import AwaazTestSupport
import AwaazWriting
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazCore
@testable import AwaazInsert

nonisolated func say(_ line: String) {
    print(line)
    guard let file = fopen("numbers.log", "a") else { return }
    fputs(line + "\n", file)
    fclose(file)
}

nonisolated func nowNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

nonisolated func ms(_ work: () -> Void) -> Double {
    let began = nowNs()
    work()
    return Double(nowNs() - began) / 1e6
}

nonisolated func report(_ name: String, _ times: [Double]) {
    let sorted = times.sorted()
    guard !sorted.isEmpty else { return say("BENCH \(name): no samples") }
    let text = { (value: Double) in String(format: "%.1f", value) }
    let count = sorted.count
    say(
        "BENCH \(name): mean \(text(sorted.reduce(0, +) / Double(count))) quarter \(text(sorted[count / 4])) three quarters \(text(sorted[count * 3 / 4]))"
    )
    say(
        "BENCH \(name): median \(text(sorted[sorted.count / 2])) worst \(text(sorted[sorted.count - 1])) ms n \(sorted.count)"
    )
}

nonisolated enum Way: String, Sendable {
    case today, press, both
}

nonisolated final class BenchFocus: FocusReading {
    private let held = Mutex(Way.today)
    let real = AccessibilityFocusReader()

    var way: Way {
        get { held.withLock { $0 } }
        set { held.withLock { $0 = newValue } }
    }

    func snapshot(locatingCaret: Bool) -> FocusSnapshot? {
        switch way {
        case .both: real.snapshot(locatingCaret: locatingCaret)
        case .press: Self.old(locatingCaret: locatingCaret)
        case .today: Self.old(locatingCaret: true)
        }
    }

    func surroundings() -> CaretSurroundings? { real.surroundings() }

    static func old(locatingCaret: Bool) -> FocusSnapshot? {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        let value: FocusedElement.Value =
            switch AccessibilityFocusReader.attribute(element, kAXValueAttribute) {
            case nil: .none
            case is String: .text
            default: .other
            }
        let caret = AccessibilityFocusReader.caret(element)
        let bounds =
            locatingCaret
            ? caret.flatMap { AccessibilityFocusReader.bounds(element, at: $0) } : nil
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let role = AccessibilityFocusReader.string(element, kAXRoleAttribute)
        let subrole = AccessibilityFocusReader.string(element, kAXSubroleAttribute)
        let settable = AccessibilityFocusReader.isSettable(element, kAXValueAttribute)
        let selectable = AccessibilityFocusReader.isSettable(element, kAXSelectedTextAttribute)
        let frame = AccessibilityFocusReader.frame(element)
        return FocusedElement(
            pid: pid, role: role, subrole: subrole, value: value, isValueSettable: settable,
            isSelectedTextSettable: selectable, caret: caret,
            frame: frame.map {
                FocusedElement.appKitRect(fromAccessibility: $0, primaryHeight: height)
            },
            caretFrame: bounds.map {
                FocusedElement.appKitRect(fromAccessibility: $0, primaryHeight: height)
            }
        ).snapshot
    }
}

nonisolated final class StampedCapture: AudioCapturing {
    private let fake = FakeCapture()
    private let asked = Mutex<UInt64?>(nil)

    var askedAt: UInt64? { asked.withLock { $0 } }
    func forget() { asked.withLock { $0 = nil } }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        asked.withLock { $0 = nowNs() }
        return try await fake.start(device: device)
    }

    func stop() async -> CaptureSummary? { await fake.stop() }
}

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct CaretBenchmark {
    static let folder: URL = {
        let folder = URL.temporaryDirectory.appending(path: "caret-bench-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    @Test func safari() async throws {
        say("BENCH trusted \(AXIsProcessTrusted()), displays \(NSScreen.screens.map(\.frame))")
        try await Self.pages("Safari", bundle: "com.apple.Safari") { file in
            let how = NSWorkspace.OpenConfiguration()
            how.activates = true
            let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.apple.Safari")!
            return try? await NSWorkspace.shared.open(
                [file], withApplicationAt: url, configuration: how)
        }
    }

    @Test func chrome() async throws {
        let binary = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        guard FileManager.default.isExecutableFile(atPath: binary) else {
            return say("BENCH Chrome: not installed")
        }
        try await Self.pages("Chrome", bundle: "com.google.Chrome") { file in
            let child = Process()
            child.executableURL = URL(filePath: binary)
            child.arguments = [
                "--use-mock-keychain", "--password-store=basic", "--no-first-run",
                "--no-default-browser-check", "--disable-gpu", "--force-renderer-accessibility",
                "--user-data-dir=\(Self.folder.appending(path: UUID().uuidString).path)",
                file.absoluteString,
            ]
            child.standardError = FileHandle.nullDevice
            child.standardOutput = FileHandle.nullDevice
            guard (try? child.run()) != nil else { return nil }
            let began = nowNs()
            while nowNs() - began < 15_000_000_000 {
                if let app = NSRunningApplication(processIdentifier: child.processIdentifier) {
                    return app
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            return nil
        }
    }

    @Test func textEdit() async throws {
        for size in [10_000, 1_000_000] {
            let file = Self.folder.appending(path: "note-\(size).txt")
            try Data(Self.text(size).utf8).write(to: file)
            let how = NSWorkspace.OpenConfiguration()
            how.activates = true
            how.arguments = ["-ApplePersistenceIgnoreState", "YES"]
            let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.apple.TextEdit")!
            let app = try await NSWorkspace.shared.open(
                [file], withApplicationAt: url, configuration: how)
            let name = "TextEdit \(size)"
            if await Self.isFocused(app, atLeast: size / 2, name) {
                await Self.setCaret(app.processIdentifier, 0..<0)
                await Self.presses(name, app.processIdentifier, [.today, .press], rounds: 7)
                await Self.pastes(name, app.processIdentifier, rounds: 9)
                if size == 10_000 {
                    _ = Darwin.kill(app.processIdentifier, SIGSTOP)
                    await Self.presses(
                        "\(name) stopped", app.processIdentifier, [.today, .press], rounds: 3)
                    await Self.pastes("\(name) stopped", app.processIdentifier, rounds: 3)
                    _ = Darwin.kill(app.processIdentifier, SIGCONT)
                }
            }
            await Self.close(app)
        }
    }

    @Test func standIn() async throws {
        let bundle = try Self.buildStandIn()
        for (name, chars, busy) in [
            ("busy in 180 ms pieces", 1_000, 180)
        ] {
            let how = NSWorkspace.OpenConfiguration()
            how.activates = true
            how.createsNewApplicationInstance = true
            how.arguments = ["--chars", "\(chars)", "--busy", "\(busy)"]
            let app = try await NSWorkspace.shared.openApplication(at: bundle, configuration: how)
            let opened = nowNs()
            if await Self.isFocused(app, atLeast: chars, name) {
                while busy > 0, nowNs() - opened < 7_000_000_000 {
                    try await Task.sleep(for: .milliseconds(100))
                }
                await Self.arms(name, app.processIdentifier, rounds: 130)
            }
            await Self.close(app)
        }
    }

    static func pages(
        _ browser: String, bundle: String, open: (URL) async -> NSRunningApplication?
    ) async throws {
        var opened = 0
        let sizes =
            browser == "Safari"
            ? [("one text", 10_000), ("one text", 20_000), ("one text", 50_000)]
            : [("one text", 5_000), ("text area", 20_000)]
        for (shape, size) in sizes {
            let name = "\(browser) \(shape) \(size)"
            let file = folder.appending(path: "\(shape.replacing(" ", with: "-"))-\(size).html")
            try Data(page(shape, size).utf8).write(to: file)
            guard let app = await open(file), await isFocused(app, atLeast: size / 2, name) else {
                say("BENCH \(name): never ready")
                if opened == 0 { return }
                continue
            }
            opened += 1
            let pid = app.processIdentifier
            if browser == "Safari" {
                let after = await pastes(name, pid, rounds: 7, [.both])
                await presses(name, pid, [.press], rounds: 7)
                await presses(name, pid, [.today], rounds: 4)
                let before = await pastes(name, pid, rounds: 4, [.press])
                say("BENCH \(name): pill before \(before), after \(after)")
            } else {
                await mixedPastes(name, pid, rounds: 15)
            }
            await close(app)
        }
        for shape in ["mixed", "lines", "one line", "empty", "right to left"] {
            let name = "\(browser) \(shape)"
            let file = folder.appending(path: "\(shape.replacing(" ", with: "-")).html")
            try Data(page(shape, 0).utf8).write(to: file)
            guard let app = await open(file), await isFocused(app, atLeast: 0, name) else {
                say("BENCH \(name): never ready")
                continue
            }
            await compare(name, app.processIdentifier)
            await close(app)
        }
    }

    static func text(_ size: Int) -> String {
        let line = "Bring the blue folder to the desk and ask for the short list, please.\n"
        return String(String(repeating: line, count: size / line.utf8.count + 1).prefix(size))
    }

    static func page(_ shape: String, _ size: Int) -> String {
        let text = Self.text(size)
        let lines = text.split(separator: "\n").map { "<div>\($0)</div>" }.joined()
        let style = "style=\"width:600px;height:300px;overflow:auto\""
        let mixed = """
            <div>Bring the <b>blue folder</b> to the desk and ask for the short list, please, before the long meeting with the whole team starts in the big room upstairs.</div><div><br></div><div>Ask \u{1F600} twice.</div><ul><li>One</li><li>Two</li></ul><div><br></div><div>caf\u{E9} <a href="#">link</a> end</div><div><br></div>
            """
        let hebrew = String(repeating: "\u{5E9}\u{5DC}\u{5D5}\u{5DD} abc ", count: 30)
        let field =
            switch shape {
            case "text area": "<textarea id=f \(style)>\(text)</textarea>"
            case "paragraphs": "<div id=f contenteditable \(style)>\(lines)</div>"
            case "mixed": "<div id=f contenteditable \(style)>\(mixed)</div>"
            case "lines":
                "<textarea id=f \(style)>\(Self.text(300))\n\nlast line is short\n\n</textarea>"
            case "one line": "<input id=f style=\"width:200px\" value=\"\(Self.text(69))\">"
            case "empty": "<div id=f contenteditable \(style)></div>"
            case "right to left": "<div id=f contenteditable dir=auto \(style)>\(hebrew)</div>"
            default: "<div id=f contenteditable \(style)>\(text)</div>"
            }
        return """
            <!doctype html><meta charset=utf-8><title>Field</title><body>\(field)<script>
            const f=document.getElementById('f');let placed=false;function g(){f.focus();
            if(placed)return;placed=true;
            if(f.value!==undefined){f.setSelectionRange(f.value.length,f.value.length)}
            else{const s=getSelection();s.selectAllChildren(f);s.collapseToEnd()}
            f.scrollTop=f.scrollHeight}
            g();addEventListener('focus',g)</script>
            """
    }

    static func rest(_ pid: pid_t) async {
        await AccessibilityRequests.askFocused(pid) {
            guard let element = AccessibilityFocusReader.focusedUIElement() else { return }
            var quick = 0
            var tries = 0
            while quick < 3, tries < 240 {
                tries += 1
                let took = ms {
                    _ = AccessibilityFocusReader.string(element, kAXSubroleAttribute)
                }
                quick = took < 20 ? quick + 1 : 0
                if quick == 0 { usleep(50_000) }
            }
        }
    }

    static func presses(
        _ name: String, _ pid: pid_t, _ ways: [Way], rounds: Int, orders: [Bool] = [false]
    ) async {
        let capture = StampedCapture()
        let focus = BenchFocus()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = capture
        parts.recognizer = FakeRecognizer(takes: Array(repeating: "hello there", count: 400))
        parts.otherAudio = FakeOtherAudio(playing: nil)
        parts.pasteboard = QuietPasteboard()
        parts.rawShortcutHeld = { false }
        parts.focus = focus
        parts.pressGivesWay = { false }
        let coordinator = TakeCoordinator(
            preview: PreviewModel(), history: HistoryModel(), vocabulary: VocabularyModel(),
            settings: Settings(
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false,
                usesScreenWords: false),
            parts: parts)
        defer { TakeCoordinator.opensFirst = true }
        let quiet = name.contains("busy") || name.contains("hung") || name.contains("stopped")
        for first in orders {
            TakeCoordinator.opensFirst = first
            for way in ways {
                focus.way = way
                var asked: [Double] = []
                var held: [Double] = []
                for _ in 0..<rounds {
                    if !quiet { await rest(pid) }
                    capture.forget()
                    let began = nowNs()
                    coordinator.hotkeyEvent(.down)
                    held.append(Double(nowNs() - began) / 1e6)
                    _ = await eventually { capture.askedAt != nil }
                    if let at = capture.askedAt { asked.append(Double(at - began) / 1e6) }
                    coordinator.hotkeyEvent(.escape)
                    _ = await eventually { !coordinator.hasTakeInFlight }
                }
                let label =
                    "\(name), caret \(way.rawValue), microphone \(first ? "before" : "after") the read"
                report("\(label): press to microphone asked", asked)
                report("\(label): main thread held", held)
            }
        }
    }

    static func arms(_ name: String, _ pid: pid_t, rounds: Int) async {
        let names = ["before", "before again", "after"]
        let readers = [BenchFocus(), BenchFocus(), BenchFocus()]
        readers[2].way = .both
        for reader in readers {
            _ = await AccessibilityRequests.askFocused(pid) { reader.snapshot(locatingCaret: true) }
        }
        var times: [[Double]] = [[], [], []]
        for _ in 0..<rounds {
            for arm in [0, 1, 2].shuffled() {
                let reader = readers[arm]
                usleep(UInt32.random(in: 0..<180_000))
                let began = nowNs()
                _ = await AccessibilityRequests.askFocused(pid) {
                    reader.snapshot(locatingCaret: true)
                }
                _ = await AccessibilityRequests.askFocused(pid) { reader.surroundings() }
                times[arm].append(Double(nowNs() - began) / 1e6)
            }
        }
        for arm in 0..<3 { report("\(name): \(names[arm])", times[arm]) }
        for arm in 0..<2 {
            let gaps = zip(times[2], times[arm]).map { $0 - $1 }
            let mean = gaps.reduce(0, +) / Double(gaps.count)
            let spread = gaps.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            let error = (spread / Double(gaps.count - 1) / Double(gaps.count)).squareRoot()
            say("BENCH \(name): after minus \(names[arm]) \(mean) standard error \(error)")
        }
        await AccessibilityRequests.askFocused(pid) {
            guard let element = AccessibilityFocusReader.focusedUIElement() else { return }
            var single: [Int32: [Double]] = [:]
            var batch: [Int32: [Double]] = [:]
            let list =
                [
                    kAXSelectedTextRangeAttribute, AccessibilityFocusReader.selectedMarkerRange,
                    AccessibilityFocusReader.chromiumNode,
                ] as CFArray
            for _ in 0..<120 {
                for isBatch in [true, false].shuffled() {
                    usleep(UInt32.random(in: 0..<180_000))
                    let began = nowNs()
                    var one: CFTypeRef?
                    var many: CFArray?
                    let code =
                        isBatch
                        ? AXUIElementCopyMultipleAttributeValues(element, list, [], &many)
                        : AXUIElementCopyAttributeValue(
                            element, kAXSelectedTextRangeAttribute as CFString, &one)
                    let took = Double(nowNs() - began) / 1e6
                    if isBatch {
                        batch[code.rawValue, default: []].append(took)
                    } else {
                        single[code.rawValue, default: []].append(took)
                    }
                }
            }
            for (code, took) in single { report("\(name): range alone, code \(code)", took) }
            for (code, took) in batch { report("\(name): three in one, code \(code)", took) }
        }
    }

    static func mixedPastes(_ name: String, _ pid: pid_t, rounds: Int) async {
        var times: [Way: [Double]] = [:]
        var points: [Way: Set<String>] = [:]
        let readers = [Way.press: BenchFocus(), .both: BenchFocus()]
        for (way, reader) in readers {
            reader.way = way
            _ = await AccessibilityRequests.askFocused(pid) { reader.snapshot(locatingCaret: true) }
        }
        for round in 0..<rounds {
            for way in round.isMultiple(of: 2) ? [Way.press, .both] : [.both, .press] {
                let focus = readers[way]!
                let began = nowNs()
                let now = await AccessibilityRequests.askFocused(pid) {
                    focus.snapshot(locatingCaret: true)
                }
                _ = await AccessibilityRequests.askFocused(pid) { focus.surroundings() }
                times[way, default: []].append(Double(nowNs() - began) / 1e6)
                points[way, default: []].insert("\(String(describing: now?.insertionPoint))")
            }
        }
        for way in [Way.press, .both] {
            let label = way == .both ? "after" : "before"
            report("\(name): mixed rounds, reads before the paste, \(label)", times[way] ?? [])
            say("BENCH \(name): mixed rounds, pill \(label) \(points[way] ?? [])")
        }
    }

    @discardableResult
    static func pastes(
        _ name: String, _ pid: pid_t, rounds: Int, _ ways: [Way] = [.press, .both]
    ) async -> [CGPoint?] {
        let quiet = name.contains("busy") || name.contains("hung") || name.contains("stopped")
        var points: [CGPoint?] = []
        for way in ways {
            let focus = BenchFocus()
            focus.way = way
            var times: [Double] = []
            var point: CGPoint?
            for _ in 0..<rounds {
                if !quiet { await rest(pid) }
                let began = nowNs()
                let now = await AccessibilityRequests.askFocused(pid) {
                    focus.snapshot(locatingCaret: true)
                }
                _ = await AccessibilityRequests.askFocused(pid) { focus.surroundings() }
                times.append(Double(nowNs() - began) / 1e6)
                point = now?.insertionPoint
                if points.isEmpty, times.count == 1 {
                    say(
                        "BENCH \(name): role \(now?.role ?? "none"), caret \(now?.caret ?? -1), frame \(String(describing: now?.frame))"
                    )
                }
            }
            points.append(point)
            report("\(name): reads before the paste, \(way == .both ? "after" : "before")", times)
        }
        say("BENCH \(name): pill aims at \(points.map { $0.map { "\($0)" } ?? "nothing" })")
        return points
    }

    static func setCaret(_ pid: pid_t, _ range: Range<Int>) async {
        await AccessibilityRequests.askFocused(pid) {
            guard let element = AccessibilityFocusReader.focusedUIElement() else { return }
            Self.select(element, range)
        }
    }

    nonisolated static func select(_ element: AXUIElement, _ range: Range<Int>) {
        var selection = CFRange(location: range.lowerBound, length: range.count)
        guard let value = AXValueCreate(.cfRange, &selection) else { return }
        AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value)
        usleep(60_000)
    }

    static func compare(_ name: String, _ pid: pid_t) async {
        await AccessibilityRequests.askFocused(pid) {
            guard let element = AccessibilityFocusReader.focusedUIElement() else {
                return say("BENCH \(name): nothing focused")
            }
            let count = AccessibilityFocusReader.selectedRange(element)?.upperBound ?? 0
            var same = 0
            var unanswered = 0
            var different: [String] = []
            var fellBack = 0
            let step = max(1, count / 60)
            for offset in stride(from: 0, through: count, by: step) {
                Self.select(element, offset..<offset)
                let caret = AccessibilityFocusReader.caret(element) ?? -1
                let old = AccessibilityFocusReader.bounds(element, at: caret)
                let marker = AccessibilityFocusReader.selectionAndMarker(element).marker
                let marked = marker.map { AccessibilityFocusReader.bounds(element, atMarker: $0) }
                let new = AccessibilityFocusReader.locatedCaret(element)
                if new.caret != caret {
                    different.append("offset \(caret) read as \(new.caret ?? -1)")
                }
                if case .found(let rect) = marked, rect == new.bounds {} else { fellBack += 1 }
                if old == nil, new.bounds == nil {
                    unanswered += 1
                } else if old == new.bounds {
                    same += 1
                } else {
                    different.append(
                        "at \(caret): offset \(old.map { "\($0)" } ?? "nil") marker \(marked.map { "\($0)" } ?? "none")"
                    )
                }
            }
            say(
                "BENCH \(name): \(count) units, same \(same), neither \(unanswered), marker not used \(fellBack), different \(different.count)"
            )
            for line in different.prefix(8) { say("BENCH \(name): \(line)") }
        }
    }

    static func isFocused(
        _ app: NSRunningApplication, atLeast count: Int, _ name: String
    ) async -> Bool {
        let pid = app.processIdentifier
        let began = nowNs()
        _ = AccessibilityStart.app(pid).map {
            AXUIElementSetAttributeValue(
                $0, AccessibilityFocusReader.manualAccessibility as CFString, kCFBooleanTrue)
        }
        var seen = -1
        var role = "none"
        while nowNs() - began < 20_000_000_000 {
            app.activate()
            try? await Task.sleep(for: .milliseconds(300))
            guard AccessibilityStart.lookUpFocusedPID() == pid else { continue }
            (role, seen) = await AccessibilityRequests.askFocused(pid) { () -> (String, Int) in
                guard let element = AccessibilityFocusReader.focusedUIElement(),
                    let field = AccessibilityWatchedField(element)
                else { return ("none", -1) }
                return (
                    AccessibilityFocusReader.string(element, kAXRoleAttribute) ?? "none",
                    (try? field.characterCount()) ?? -1
                )
            }
            if ["AXTextArea", "AXTextField"].contains(role), seen >= count {
                try? await Task.sleep(for: .milliseconds(500))
                return true
            }
        }
        say(
            "BENCH \(name): not ready, ended \(app.isTerminated), front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"), role \(role), characters \(seen)"
        )
        return false
    }

    static func close(_ app: NSRunningApplication) async {
        app.forceTerminate()
        let began = nowNs()
        while !app.isTerminated, nowNs() - began < 5_000_000_000 {
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(500))
    }

    static func loaded(_ work: () async -> Void) async {
        let children = (0..<ProcessInfo.processInfo.activeProcessorCount * 2).compactMap {
            _ -> Process? in
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/yes")
            child.standardOutput = FileHandle.nullDevice
            return (try? child.run()) == nil ? nil : child
        }
        await work()
        for child in children { child.terminate() }
    }

    static let standInSource = """
        import AppKit
        let arguments = CommandLine.arguments
        func value(_ name: String) -> Int {
            guard let at = arguments.firstIndex(of: name) else { return 0 }
            return Int(arguments[at + 1]) ?? 0
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 400, height: 300), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.title = "Bench stand-in"
        let scroll = NSTextView.scrollableTextView()
        let text = scroll.documentView as! NSTextView
        let line = "the plan for the garden is set and the seeds are here\\n"
        text.string = String(repeating: line, count: value("--chars") / line.count + 1)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(text)
        let busy = value("--busy")
        if busy > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                let timer = Timer(timeInterval: 0.001, repeats: true) { _ in
                    usleep(UInt32(busy) * 1000)
                }
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        app.activate()
        app.run()
        """

    static func buildStandIn() throws -> URL {
        let bundle = folder.appending(path: "Bench.app")
        let programs = bundle.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
        let source = folder.appending(path: "main.swift")
        try standInSource.write(to: source, atomically: true, encoding: .utf8)
        let plist: NSDictionary = [
            "CFBundleExecutable": "Bench", "CFBundleIdentifier": "com.example.bench.front",
            "CFBundlePackageType": "APPL", "NSPrincipalClass": "NSApplication",
        ]
        try plist.write(to: bundle.appending(path: "Contents/Info.plist"))
        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/xcrun")
        compiler.arguments = [
            "swiftc", "-O", source.path, "-o", programs.appending(path: "Bench").path,
        ]
        try compiler.run()
        compiler.waitUntilExit()
        #expect(compiler.terminationStatus == 0)
        return bundle
    }
}
