import AppKit
import ApplicationServices
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0011 D384
    @Suite @MainActor struct ScrollProbe {
        enum Input: String, CaseIterable {
            case notch
            case trackpad
            case knob
            case axValue
            case pageUp
            case trackClick
            case axScroll
            case axStep
            case axPage
            case keyPageUp
            case keyPageDown
            case keyUp
            case keyDown
            case keyHome
            case keyEnd
            case keySpace
            case keyShiftSpace

            var key: (code: CGKeyCode, flags: CGEventFlags)? {
                switch self {
                case .keyPageUp: (code: 116, flags: [])
                case .keyPageDown: (code: 121, flags: [])
                case .keyUp: (code: 126, flags: [])
                case .keyDown: (code: 125, flags: [])
                case .keyHome: (code: 115, flags: [])
                case .keyEnd: (code: 119, flags: [])
                case .keySpace: (code: 49, flags: [])
                case .keyShiftSpace: (code: 49, flags: .maskShift)
                default: nil
                }
            }

            static var keys: [Input] { allCases.filter { $0.key != nil } }
        }

        enum Session: String {
            case plain
            case assisted
            case keyboard
            case bars
        }

        enum State: String, CaseIterable {
            case rest
            case jump
            case catchUp
            case idle
            case resume
            case pages
            case settle
        }

        static let folder = E2EEnvironment.artifacts.appending(
            path: "scroll-probe", directoryHint: .isDirectory)
        static let pageUp: CGKeyCode = 116

        static let moving: [Input] = [
            .notch, .trackpad, .knob, .axValue, .trackClick, .axScroll, .axStep, .axPage,
        ]

        static let unmarked: [Input] = [.axScroll, .axPage]

        static func plan(loaded: Bool, _ kind: Session) -> [(State, Input, Int)] {
            let settles: [(State, Input, Int)] = Array(
                repeating: (State.settle, Input.notch, 0), count: kind == .bars ? 5 : 2)
            if kind == .bars { return settles + [(State.idle, Input.notch, 0)] }
            guard kind != .keyboard else { return [] }
            let assisted = kind == .assisted
            let inputs: [Input] = assisted ? unmarked : Input.allCases.filter { $0.key == nil }
            let moves: [Input] = assisted ? unmarked : moving
            let rest: [(State, Input, Int)] = inputs.map { (State.rest, $0, 0) }
            let jump: [(State, Input, Int)] = [0, 100].flatMap { delay in
                moves.map { (State.jump, $0, delay) }
            }
            let once: [(State, Input, Int)] = moves.map { (State.catchUp, $0, 0) }
            let catchUp: [(State, Input, Int)] = Array(
                repeating: once, count: loaded ? 3 : 2
            ).flatMap { $0 }
            let idles = assisted ? (loaded ? 1 : 0) : (loaded ? 3 : 1)
            let idle: [(State, Input, Int)] = Array(
                repeating: (State.idle, Input.notch, 0), count: idles)
            let resume: [(State, Input, Int)] = Array(
                repeating: (State.resume, Input.notch, 0), count: assisted ? 0 : 2)
            let pages: [(State, Input, Int)] = [(State.pages, Input.axPage, 0)]
            return rest + jump + catchUp + idle + resume + pages + (assisted ? [] : settles)
        }

        static func keyPlan(_ keys: [Input], rounds: Int) -> [(State, Input, Int)] {
            let rest: [(State, Input, Int)] = keys.map { (State.rest, $0, 0) }
            let jump: [(State, Input, Int)] = [0, 100].flatMap { delay in
                keys.map { (State.jump, $0, delay) }
            }
            let once: [(State, Input, Int)] = keys.map { (State.catchUp, $0, 0) }
            let catchUp = Array(repeating: once, count: rounds).flatMap { $0 }
            return rest + jump + catchUp
        }

        static var swipe: [Pointer.Wheel] {
            let touch = [Pointer.Wheel(phase: 128), Pointer.Wheel(pixels: 2, phase: 1)]
            let moving = Array(repeating: Pointer.Wheel(pixels: 8, phase: 2), count: 6)
            let lifted = [Pointer.Wheel(phase: 4), Pointer.Wheel(pixels: 6, momentum: 1)]
            let gliding = [5, 4, 4, 3, 2, 2, 1, 1].map { Pointer.Wheel(pixels: $0, momentum: 2) }
            return touch + moving + lifted + gliding + [Pointer.Wheel(momentum: 3)]
        }

        struct Panel {
            let app: AppSession
            let panel: AXElement
            let lines: AXElement
            let bar: AXElement
            let middle: CGPoint
            let tail: Tail
            let record: Record
        }

        @Test func everyInputInEveryListState() async throws {
            try Skip.unlessThePersonIsAway()
            try FileManager.default.createDirectory(
                at: Self.folder, withIntermediateDirectories: true)
            let record = Record(file: Self.folder.appending(path: "inputs.log"))
            for kind in [Session.plain, .assisted, .keyboard, .bars] {
                try await Self.session(kind, record)
            }
        }

        static func session(_ kind: Session, _ record: Record) async throws {
            let appLog = folder.appending(
                path: kind == .plain ? "app.log" : "app-\(kind.rawValue).log")
            record.note("session \(kind.rawValue)")
            try await withApp(
                opensWindow: false,
                arguments: { _ in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, MeetingLive.heard,
                        E2EMode.holdToTalkFlag, PanelProbe.flag,
                        appLog.path(percentEncoded: false), PanelProbe.seedFlag,
                    ] + (kind == .assisted ? [PanelProbe.assistedFlag] : [])
                        + (kind == .keyboard ? ["-AppleKeyboardUIMode", "2"] : [])
                        + (kind == .bars ? ["-AppleShowScrollBars", "Always"] : [])
                }
            ) { app in
                try #require(app.statusItem).press()
                try await app.pressStatusMenuItem(MeetingMenu.recordTitle(MeetingLive.parley))
                try await Wait.until("the recording item") {
                    MeetingLive.item(app).contains("recording a call")
                }
                let panel = try await MeetingLive.openPanel(app)
                let lines = try #require(panel.first(.id("meeting.lines")))
                let bar = try await Wait.value("the scroller", timeout: .seconds(30)) {
                    MeetingLive.scrollBar(lines)
                }
                try await Wait.until("the panel at the newest line", timeout: .seconds(30)) {
                    MeetingLive.position(bar) > 0.99
                }
                let area = try #require(lines.frame)
                let back = try #require(Pointer.location)
                defer { Pointer.moveBackIfAllowed(to: back) }
                let probe = Panel(
                    app: app, panel: panel, lines: lines, bar: bar,
                    middle: CGPoint(x: area.midX, y: area.midY), tail: Tail(file: appLog),
                    record: record)
                record.note(
                    "lines \(area) bar \(bar.frame.map { "\($0)" } ?? "none")"
                        + " keys \(MeetingLive.holdsTheKeys(app)) cores"
                        + " \(ProcessInfo.processInfo.activeProcessorCount)")
                record.note(
                    "actions area \(lines.role ?? "none") \(lines.actions)"
                        + " bar \(bar.role ?? "none") \(bar.actions)"
                        + " row \(Self.rowAbove(probe)?.actions ?? [])")
                var keys: [Input] = []
                do {
                    switch kind {
                    case .plain:
                        keys = try await Self.scan(probe, ["opened", "clicked"], Input.keys)
                    case .keyboard:
                        let quiet = Input.keys.filter { ![.keySpace, .keyShiftSpace].contains($0) }
                        keys = try await Self.scan(
                            probe, ["opened", "tab 1", "tab 2", "tab 3", "tab 4"], quiet,
                            stopsAtFirst: true)
                    case .assisted, .bars:
                        break
                    }
                } catch {
                    record.note("scan error \(error)")
                }
                var refusal: Presence.Refusal?
                for loaded in [false, true] where refusal == nil {
                    let trials =
                        Self.plan(loaded: loaded, kind)
                        + Self.keyPlan(keys, rounds: kind == .keyboard ? 1 : 2)
                    if trials.isEmpty { continue }
                    let burners = try loaded ? Self.burners() : []
                    record.note("load \(loaded) burners \(burners.count)")
                    for (state, input, delay) in trials where refusal == nil {
                        do {
                            try await Self.trial(state, input, delay, loaded: loaded, probe)
                        } catch {
                            record.note("trial error \(error)")
                            refusal = Pointer.refusal()
                        }
                    }
                    for burner in burners { _ = await burner.stop() }
                }
                record.note("done")
                try #require(app.statusItem).press()
                try await Wait.until("a second click to close the panel") {
                    MeetingLive.window(app, holding: "meeting.panel") == nil
                }
                if let refusal { try Skip.becausePointerRefused(refusal) }
            }
        }

        static func trial(
            _ state: State, _ input: Input, _ delay: Int, loaded: Bool, _ probe: Panel
        ) async throws {
            let load = loaded ? "loaded" : "unloaded"
            let name =
                [.idle, .resume, .pages, .settle].contains(state)
                ? "\(state.rawValue) \(load)"
                : "\(state.rawValue) \(input.rawValue) \(load)"
                    + (state == .jump ? " after \(delay) ms" : "")
            probe.record.note("trial \(name) begin")
            try Pointer.move(
                to: [.knob, .trackClick].contains(input) ? barSpot(input, probe) : probe.middle)
            var row: AXElement?
            switch state {
            case .idle:
                try await follow(probe)
                try await watchIdle(probe)
                probe.record.note("trial \(name) end \(ending(probe))")
                return
            case .resume:
                try await follow(probe)
                try await resume(probe)
                probe.record.note("trial \(name) end \(ending(probe))")
                return
            case .pages:
                try await follow(probe)
                try await pages(probe)
                probe.record.note("trial \(name) end \(ending(probe))")
                return
            case .settle:
                try await settle(probe)
                probe.record.note("trial \(name) end \(ending(probe))")
                return
            case .rest:
                try await follow(probe)
                _ = try await probe.tail.next("a new line", timeout: .seconds(8), grew)
                let quiet = try await probe.tail.quiet(for: 700, timeout: 4000)
                probe.record.note("rest quiet \(quiet)")
                if input == .axScroll { row = rowAbove(probe) }
            case .catchUp:
                try await follow(probe)
                if [.knob, .trackClick].contains(input) {
                    try await reveal(barSpot(input, probe), probe)
                }
                if input == .axScroll { row = rowAbove(probe) }
                let line = try await probe.tail.next("a catch-up", timeout: .seconds(8)) {
                    $0.contains("scroll bottom")
                }
                probe.record.note("saw \(line)")
            case .jump:
                let latest = try await leave(probe)
                if input == .axScroll { row = rowAbove(probe) }
                if [.knob, .trackClick].contains(input) {
                    try await reveal(barSpot(input, probe), probe)
                }
                probe.record.note("press latest")
                try latest.press()
                probe.record.note("pressed")
                if delay > 0 { try await pause(delay) }
            }
            try await send(input, state, row, probe)
            try await pause(1500)
            probe.record.note("trial \(name) end \(ending(probe))")
        }

        static func leave(_ probe: Panel) async throws -> AXElement {
            try probe.bar.set("AXValue", 0.3 as NSNumber)
            let shown = try? await probe.app.element(
                .id("meeting.latest"), in: probe.panel, timeout: .seconds(2))
            if shown == nil {
                probe.record.note("no latest after the ax move, notches instead")
                for _ in 0..<3 {
                    try Pointer.scroll(Pointer.Wheel(lines: 1), at: probe.middle)
                    try await pause(30)
                }
            }
            let latest = try await probe.app.element(.id("meeting.latest"), in: probe.panel)
            _ = try await probe.tail.quiet(for: 500, timeout: 4000)
            return latest
        }

        static func settle(_ probe: Panel) async throws {
            try await follow(probe)
            let latest = try await leave(probe)
            probe.record.note("press latest")
            try latest.press()
            probe.record.note("pressed")
            let line = try? await probe.tail.next("a new line", timeout: .seconds(8), grew)
            probe.record.note("settle next line \(line != nil)")
            let quiet = try await probe.tail.quiet(for: 700, timeout: 4000)
            probe.record.note("settle rests quiet \(quiet) \(resting(probe))")
        }

        static func resting(_ probe: Panel) -> String {
            _ = probe.tail.lines()
            guard let rest = probe.tail.rest else { return "short unknown" }
            let bottom = rest.content - rest.visible
            let clip = probe.tail.clip.map { String(format: "%.1f", bottom - $0) } ?? "unknown"
            return "short \(String(format: "%.1f", bottom - rest.offset)) clip short \(clip)"
                + " following \(probe.tail.following.map { "\($0)" } ?? "unknown")"
                + " latest \(probe.panel.first(.id("meeting.latest")) != nil)"
        }

        static func ending(_ probe: Panel) -> String {
            _ = probe.tail.lines()
            return "position \(MeetingLive.position(probe.bar))"
                + " latest \(probe.panel.first(.id("meeting.latest")) != nil)"
                + " following \(probe.tail.following.map { "\($0)" } ?? "unknown")"
                + " keys \(MeetingLive.holdsTheKeys(probe.app))"
        }

        static func send(
            _ input: Input, _ state: State, _ row: AXElement?, _ probe: Panel
        ) async throws {
            if state == .rest, [.knob, .trackClick].contains(input) {
                try await reveal(barSpot(input, probe), probe)
            }
            switch input {
            case .notch:
                let wheel = Pointer.Wheel(lines: 1)
                probe.record.note("input \(wheel)")
                try Pointer.scroll(wheel, at: probe.middle)
            case .trackpad:
                for wheel in swipe {
                    probe.record.note("input \(wheel)")
                    try Pointer.scroll(wheel, at: probe.middle)
                    try await pause(16)
                }
            case .knob:
                let spot = knobSpot(probe.bar)
                try Pointer.move(to: spot)
                probe.record.note("input knob down at \(spot)")
                try Pointer.mouse(.leftMouseDown, at: spot)
                for step in 1...6 {
                    try await pause(16)
                    let to = CGPoint(x: spot.x, y: spot.y - CGFloat(step * 5))
                    probe.record.note("input knob drag to \(to)")
                    try Pointer.mouse(.leftMouseDragged, at: to)
                }
                try await pause(16)
                probe.record.note("input knob up")
                try Pointer.mouse(.leftMouseUp, at: CGPoint(x: spot.x, y: spot.y - 30))
            case .axValue:
                probe.record.note("input ax value 0.5")
                try probe.bar.set("AXValue", 0.5 as NSNumber)
            case .pageUp:
                probe.record.note("input page up keys \(MeetingLive.holdsTheKeys(probe.app))")
                Keyboard.press(pageUp, to: probe.app.pid)
            case .trackClick:
                let spot = barSpot(.trackClick, probe)
                try Pointer.move(to: spot)
                probe.record.note("input track click down at \(spot)")
                try Pointer.mouse(.leftMouseDown, at: spot)
                try await pause(60)
                probe.record.note("input track click up")
                try Pointer.mouse(.leftMouseUp, at: spot)
            case .axScroll:
                guard let row else {
                    probe.record.note("input ax scroll to visible: no row above the view")
                    return
                }
                probe.record.note(
                    "input ax scroll to visible \(row.role ?? "none") \(row.frame.map { "\($0)" } ?? "none")"
                )
                do {
                    try row.perform("AXScrollToVisible")
                } catch {
                    probe.record.note("input ax scroll to visible failed \(error)")
                }
            case .axStep:
                guard probe.bar.actions.contains("AXDecrement") else {
                    probe.record.note("input ax decrement: the bar offers \(probe.bar.actions)")
                    return
                }
                probe.record.note("input ax decrement")
                do {
                    try probe.bar.perform("AXDecrement")
                } catch {
                    probe.record.note("input ax decrement failed \(error)")
                }
            case .axPage:
                page("AXScrollUpByPage", probe)
            case .keyPageUp, .keyPageDown, .keyUp, .keyDown, .keyHome, .keyEnd, .keySpace,
                .keyShiftSpace:
                press(input, probe)
            }
        }

        static func press(_ input: Input, _ probe: Panel) {
            guard let key = input.key else { return }
            probe.record.note(
                "input key \(input.rawValue) keys \(MeetingLive.holdsTheKeys(probe.app))")
            Keyboard.press(key.code, flags: key.flags, to: probe.app.pid)
        }

        static func scan(
            _ probe: Panel, _ focuses: [String], _ keys: [Input], stopsAtFirst: Bool = false
        ) async throws -> [Input] {
            var movers: [Input] = []
            for focus in focuses {
                if focus == "clicked" {
                    probe.record.note("click a line at \(probe.middle)")
                    try Pointer.move(to: probe.middle)
                    try Pointer.mouse(.leftMouseDown, at: probe.middle)
                    try await pause(60)
                    try Pointer.mouse(.leftMouseUp, at: probe.middle)
                    try await pause(200)
                } else if focus.hasPrefix("tab") {
                    probe.record.note("press tab")
                    Keyboard.press(Keyboard.tab, to: probe.app.pid)
                    try await pause(300)
                }
                for input in keys {
                    try probe.bar.set("AXValue", 0.5 as NSNumber)
                    _ = try await probe.tail.quiet(for: 300, timeout: 3000)
                    let before = MeetingLive.position(probe.bar)
                    press(input, probe)
                    var moved = false
                    var said = "no key note"
                    for _ in 0..<70 {
                        for line in probe.tail.lines() {
                            if line.contains(" key moves ") {
                                said = String(line.split(separator: "|").first ?? "")
                            }
                            if line.contains("key moves true") || line.contains(" clip clip y ") {
                                moved = true
                            }
                        }
                        try await pause(10)
                    }
                    probe.record.note(
                        "scan \(focus) \(input.rawValue) moved \(moved) from \(before)"
                            + " to \(MeetingLive.position(probe.bar)) app \(said)")
                    if moved, !movers.contains(input) { movers.append(input) }
                }
                if stopsAtFirst, !movers.isEmpty { break }
            }
            probe.record.note("scan movers \(movers.map(\.rawValue))")
            return movers
        }

        static func page(_ action: String, _ probe: Panel) {
            probe.record.note("input ax \(action)")
            do {
                try probe.lines.perform(action)
            } catch {
                probe.record.note("input ax \(action) failed \(error)")
            }
        }

        static func reveal(_ spot: CGPoint, _ probe: Panel) async throws {
            let beside = CGPoint(x: spot.x - 6, y: spot.y)
            probe.record.note("reveal the scroller near \(spot)")
            try Pointer.move(to: beside)
            try Pointer.scroll(Pointer.Wheel(phase: 128), at: beside)
            try await pause(60)
            try Pointer.scroll(Pointer.Wheel(phase: 8), at: beside)
            try await pause(80)
            try Pointer.move(to: spot)
            try await pause(150)
        }

        static func barSpot(_ input: Input, _ probe: Panel) -> CGPoint {
            guard input == .trackClick else { return knobSpot(probe.bar) }
            let frame = probe.bar.frame ?? .zero
            return CGPoint(x: frame.maxX - 4, y: frame.minY + 10)
        }

        static func rowAbove(_ probe: Panel) -> AXElement? {
            guard let area = probe.lines.frame else { return nil }
            let framed = probe.lines.descendants(maxDepth: 12).compactMap { element in
                element.frame.map { (element, $0) }
            }
            let rows = framed.filter { $0.1.height > 8 && $0.1.width > area.width / 2 }
            let above = rows.filter { $0.1.maxY <= area.minY + 2 }.max { $0.1.maxY < $1.1.maxY }
            let cut = rows.filter { $0.1.minY < area.minY && $0.1.maxY > area.minY }.first
            return (above ?? cut)?.0
        }

        static func watchIdle(_ probe: Panel) async throws {
            probe.record.note("idle watch begins")
            var grown = 0
            var asked = 0
            var stopped = 0
            for _ in 0..<1000 {
                for line in probe.tail.lines() {
                    if grew(line) { grown += 1 }
                    if line.contains("scroll bottom") { asked += 1 }
                    if line.contains(" following false ") { stopped += 1 }
                }
                try await pause(10)
            }
            probe.record.note(
                "idle watch ends lines grew \(grown) catch-ups \(asked) following false \(stopped)")
        }

        static func resume(_ probe: Panel) async throws {
            _ = try await probe.tail.quiet(for: 300, timeout: 3000)
            for _ in 0..<2 {
                let wheel = Pointer.Wheel(lines: 1)
                probe.record.note("input \(wheel)")
                try Pointer.scroll(wheel, at: probe.middle)
                try await pause(150)
            }
            var down = 0
            while down < 30, MeetingLive.position(probe.bar) < 0.99995 {
                let wheel = Pointer.Wheel(lines: -3)
                probe.record.note("input \(wheel)")
                try Pointer.scroll(wheel, at: probe.middle)
                down += 1
                try await pause(100)
            }
            let past = Pointer.Wheel(lines: -3)
            probe.record.note("input \(past) past the bottom after \(down)")
            try Pointer.scroll(past, at: probe.middle)
            try await pause(800)
            probe.record.note("resume down \(ending(probe))")
            let line = try? await probe.tail.next("a new line", timeout: .seconds(8), grew)
            let caught = try? await probe.tail.next("a catch-up", timeout: .seconds(2)) {
                $0.contains("scroll bottom")
            }
            probe.record.note("resume next line \(line != nil) followed \(caught != nil)")
        }

        static func pages(_ probe: Panel) async throws {
            _ = try await probe.tail.quiet(for: 300, timeout: 3000)
            page("AXScrollUpByPage", probe)
            try await pause(300)
            var down = 0
            while down < 6, MeetingLive.position(probe.bar) < 0.99995 {
                page("AXScrollDownByPage", probe)
                down += 1
                try await pause(200)
            }
            page("AXScrollDownByPage", probe)
            try await pause(800)
            probe.record.note("pages down after \(down) \(ending(probe))")
            let line = try? await probe.tail.next("a new line", timeout: .seconds(8), grew)
            let caught = try? await probe.tail.next("a catch-up", timeout: .seconds(2)) {
                $0.contains("scroll bottom")
            }
            probe.record.note("pages next line \(line != nil) followed \(caught != nil)")
        }

        static func follow(_ probe: Panel) async throws {
            for _ in 0..<3 {
                if let latest = probe.panel.first(.id("meeting.latest")) {
                    probe.record.note("press latest to follow")
                    try latest.press()
                }
                try await Wait.until("the newest line in view", timeout: .seconds(8)) {
                    MeetingLive.position(probe.bar) > 0.99
                        && probe.panel.first(.id("meeting.latest")) == nil
                }
                _ = try await probe.tail.quiet(for: 400, timeout: 3000)
                if probe.tail.following != false { return }
                probe.record.note("at the bottom but not following, waiting for a line")
                _ = try? await probe.tail.next("a new line", timeout: .seconds(8), grew)
            }
        }

        nonisolated static func grew(_ line: String) -> Bool {
            let parts = line.split(separator: " ")
            guard parts.count > 8, parts[2] == "moved", parts[7] == "->" else { return false }
            return parts[4].split(separator: "/").last != parts[8].split(separator: "/").last
        }

        static func knobSpot(_ bar: AXElement) -> CGPoint {
            let knob = bar.children.first { $0.role == "AXValueIndicator" }?.frame
            if let knob, knob.height > 0 { return CGPoint(x: knob.midX, y: knob.midY) }
            let frame = bar.frame ?? .zero
            let value = MeetingLive.position(bar)
            return CGPoint(x: frame.maxX - 4, y: frame.minY + 8 + (frame.height - 16) * value)
        }

        static func pause(_ ms: Int) async throws {
            try await Task.sleep(for: .milliseconds(ms))
        }

        static func burners() throws -> [ChildProcess] {
            try (0..<max(10, ProcessInfo.processInfo.activeProcessorCount * 2)).map { _ in
                try ChildProcess(
                    URL(filePath: "/usr/bin/nice"), ["-n", "5", "/usr/bin/yes"],
                    output: FileHandle.nullDevice)
            }
        }

        final class Record {
            private let handle: FileHandle?

            init(file: URL) {
                FileManager.default.createFile(
                    atPath: file.path(percentEncoded: false), contents: nil)
                handle = try? FileHandle(forWritingTo: file)
            }

            func note(_ text: String) {
                let now = String(format: "%.4f", ProcessInfo.processInfo.systemUptime)
                try? handle?.write(contentsOf: Data("T \(now) \(text)\n".utf8))
            }
        }

        final class Tail {
            let file: URL
            private(set) var following: Bool?
            private(set) var rest: (offset: Double, content: Double, visible: Double)?
            private(set) var clip: Double?
            private var offset: UInt64 = 0
            private var partial = ""

            init(file: URL) {
                self.file = file
            }

            func lines() -> [String] {
                guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
                defer { try? handle.close() }
                guard (try? handle.seek(toOffset: offset)) != nil,
                    let data = try? handle.readToEnd(), !data.isEmpty
                else { return [] }
                offset += UInt64(data.count)
                var parts = (partial + String(decoding: data, as: UTF8.self))
                    .components(separatedBy: "\n")
                partial = parts.removeLast()
                for part in parts {
                    if part.contains(" following true ") { following = true }
                    if part.contains(" following false ") { following = false }
                    let words = part.split(separator: " ")
                    if words.count > 10, words[2] == "moved", words[7] == "->" {
                        let place = words[8].split(separator: "/").compactMap { Double($0) }
                        if place.count == 2, let visible = Double(words[10]) {
                            rest = (place[0], place[1], visible)
                        }
                    }
                    if words.count > 5, words[2] == "clip", words[3] == "clip",
                        let y = Double(words[5])
                    {
                        clip = y
                    }
                }
                return parts
            }

            func next(
                _ what: String, timeout: Duration, _ match: (String) -> Bool
            ) async throws -> String {
                let tries = Int(timeout.components.seconds) * 500
                for _ in 0..<tries {
                    if let line = lines().first(where: match) { return line }
                    try await ScrollProbe.pause(2)
                }
                throw E2EError("no \(what) in the app's probe log within \(timeout)")
            }

            func quiet(for span: Int, timeout: Int) async throws -> Bool {
                var still = 0
                for _ in 0..<(timeout / 10) {
                    still = lines().isEmpty ? still + 10 : 0
                    if still >= span { return true }
                    try await ScrollProbe.pause(10)
                }
                return false
            }
        }
    }
}
