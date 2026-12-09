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
        }

        enum State: String, CaseIterable {
            case rest
            case jump
            case catchUp
        }

        static let folder = E2EEnvironment.artifacts.appending(
            path: "scroll-probe", directoryHint: .isDirectory)
        static let pageUp: CGKeyCode = 116

        static let moving: [Input] = [.notch, .trackpad, .knob, .axValue]

        static func plan(loaded: Bool) -> [(State, Input, Int)] {
            let rest: [(State, Input, Int)] = Input.allCases.map { (State.rest, $0, 0) }
            let jump: [(State, Input, Int)] = [0, 100].flatMap { delay in
                moving.map { (State.jump, $0, delay) }
            }
            let once: [(State, Input, Int)] = moving.map { (State.catchUp, $0, 0) }
            let catchUp: [(State, Input, Int)] = Array(
                repeating: once, count: loaded ? 3 : 2
            ).flatMap { $0 }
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
            let appLog = Self.folder.appending(path: "app.log")
            let record = Record(file: Self.folder.appending(path: "inputs.log"))
            try await withApp(
                opensWindow: false,
                arguments: { _ in
                    [
                        MeetingFixture.flag, E2EMode.heardFlag, MeetingLive.heard,
                        E2EMode.holdToTalkFlag, PanelProbe.flag,
                        appLog.path(percentEncoded: false), PanelProbe.seedFlag,
                    ]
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
                var refusal: Presence.Refusal?
                for loaded in [false, true] where refusal == nil {
                    let burners = try loaded ? Self.burners() : []
                    record.note("load \(loaded) burners \(burners.count)")
                    for (state, input, delay) in Self.plan(loaded: loaded) where refusal == nil {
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
            let name =
                "\(state.rawValue) \(input.rawValue) \(loaded ? "loaded" : "unloaded")"
                + (state == .jump ? " after \(delay) ms" : "")
            probe.record.note("trial \(name) begin")
            try Pointer.move(to: input == .knob ? knobSpot(probe.bar) : probe.middle)
            switch state {
            case .rest:
                try await follow(probe)
                _ = try await probe.tail.next("a new line", timeout: .seconds(8), grew)
                let quiet = try await probe.tail.quiet(for: 700, timeout: 4000)
                probe.record.note("rest quiet \(quiet)")
            case .catchUp:
                try await follow(probe)
                let line = try await probe.tail.next("a catch-up", timeout: .seconds(8)) {
                    $0.contains("scroll bottom")
                }
                probe.record.note("saw \(line)")
            case .jump:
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
                probe.record.note("press latest")
                try latest.press()
                probe.record.note("pressed")
                if delay > 0 { try await pause(delay) }
            }
            try await send(input, probe)
            try await pause(1500)
            probe.record.note(
                "trial \(name) end position \(MeetingLive.position(probe.bar))"
                    + " latest \(probe.panel.first(.id("meeting.latest")) != nil)"
                    + " keys \(MeetingLive.holdsTheKeys(probe.app))")
        }

        static func send(_ input: Input, _ probe: Panel) async throws {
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
            }
        }

        static func follow(_ probe: Panel) async throws {
            if let latest = probe.panel.first(.id("meeting.latest")) {
                probe.record.note("press latest to follow")
                try latest.press()
            }
            try await Wait.until("the newest line in view", timeout: .seconds(8)) {
                MeetingLive.position(probe.bar) > 0.99
                    && probe.panel.first(.id("meeting.latest")) == nil
            }
            _ = try await probe.tail.quiet(for: 400, timeout: 3000)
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
