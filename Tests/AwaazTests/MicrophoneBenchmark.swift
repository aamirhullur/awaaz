import AVFoundation
import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazMeetings
import AwaazStore
import AwaazTestSupport
import CoreAudio
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazAudio

nonisolated func hostNow() -> Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

nonisolated struct HeardBuffer: Sendable {
    let arrived: Double
    let start: Double
    let samples: [Float]

    var end: Double { start + Double(samples.count) / 16_000 }
}

nonisolated struct Heard: Sendable {
    var asked: Double
    var opened: Double?
    var error: String?
    var buffers: [HeardBuffer] = []
    var stopped: Double?
}

nonisolated final class WatchedCapture: AudioCapturing {
    private let real: MicrophoneCapture
    private let device: AudioDevice?
    private let runs = Mutex<[Heard]>([])
    private let firstDevice = Mutex<AudioDevice?>(nil)

    init(_ real: MicrophoneCapture, device: AudioDevice?) {
        self.real = real
        self.device = device
    }

    var failure: CaptureError? { real.failure }

    func take() -> [Heard] {
        runs.withLock { runs in
            defer { runs = [] }
            return runs
        }
    }

    func openFirst(_ device: AudioDevice) { firstDevice.withLock { $0 = device } }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: .now, preRoll: true)
    }

    func start(
        device picked: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        let index = runs.withLock { runs in
            runs.append(Heard(asked: hostNow()))
            return runs.count - 1
        }
        let first = firstDevice.withLock { first in
            defer { first = nil }
            return first
        }
        do {
            let inner = try await real.start(
                device: first ?? device ?? picked, pressed: pressed, preRoll: preRoll)
            runs.withLock { $0[index].opened = hostNow() }
            let (outer, continuation) = AsyncStream<CapturedBuffer>.makeStream()
            Task.detached(priority: .userInitiated) { [self] in
                for await buffer in inner {
                    note(buffer, in: index)
                    continuation.yield(buffer)
                }
                continuation.finish()
            }
            return outer
        } catch {
            runs.withLock { $0[index].error = "\(error)" }
            throw error
        }
    }

    private func note(_ buffer: CapturedBuffer, in index: Int) {
        guard let data = buffer.buffer.floatChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: data, count: Int(buffer.buffer.frameLength)))
        let heard = HeardBuffer(
            arrived: hostNow(), start: AVAudioTime.seconds(forHostTime: buffer.time.hostTime),
            samples: samples)
        runs.withLock { runs in
            if runs.indices.contains(index) { runs[index].buffers.append(heard) }
        }
    }

    func stop() async -> CaptureSummary? {
        let summary = await real.stop()
        runs.withLock { runs in
            if let last = runs.lastIndex(where: { $0.opened != nil && $0.stopped == nil }) {
                runs[last].stopped = hostNow()
            }
        }
        return summary
    }

    func warm(_ device: AudioDevice?) async { await real.keepReady(on: device) }
}

nonisolated final class SlowRead: AccessibilityReading {
    private let timeouts = Mutex(0)
    private let during = Mutex<(@Sendable () -> Void)?>(nil)

    func lasts(_ count: Int) { timeouts.withLock { $0 = count } }
    func meanwhile(_ work: @escaping @Sendable () -> Void) { during.withLock { $0 = work } }

    func frontmostApp() -> FrontmostApp? {
        let work = during.withLock { during in
            defer { during = nil }
            return during
        }
        if let work { DispatchQueue.global(qos: .userInitiated).async(execute: work) }
        for _ in 0..<timeouts.withLock({ $0 }) { usleep(200_000) }
        return FrontmostApp(bundleID: "com.example.notes", name: "Notes", pid: 42)
    }

    func windowTitle(pid: pid_t) -> String? { "Garden plan" }
    func focusedText() -> FocusedText { FocusedText() }
}

nonisolated final class RampSource: Sendable {
    private let frame = Atomic<Int>(0)
    let period: Int

    init(period: Int) { self.period = period }

    func fill(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        let first = frame.add(frames, ordering: .relaxed).oldValue
        for buffer in UnsafeMutableAudioBufferListPointer(list) {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for index in 0..<frames {
                data[index] = 0.5 * Float((first + index) % period) / Float(period)
            }
        }
    }

    func node(_ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { [self] _, _, frames, list in
            fill(list, frames: Int(frames))
            return noErr
        }
    }
}

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct MicrophoneBenchmark {
    struct Bench {
        let coordinator: TakeCoordinator
        let capture: WatchedCapture
        let read: SlowRead
        let store: TakeStore
        let preview: PreviewModel
    }

    struct Take {
        var pressed = 0.0
        var released = 0.0
        var runs: [Heard] = []
    }

    struct Signal {
        var breaks = 0
        var loudest: Float = 0
        var slope: Float = 0
    }

    static let folder: URL = {
        let folder = URL.temporaryDirectory.appending(path: "mic-bench-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func real() -> MicrophoneCapture {
        real(opening: { device throws(CaptureError) in try DeviceInput(device: device.id) })
    }

    static func real(opening open: @escaping MicrophoneCapture.Opener) -> MicrophoneCapture {
        MicrophoneCapture(
            open: open, bridge: { AudioDevices.bridge(for: $0) }, authorization: { .authorized },
            tail: { MicrophoneCapture.tail(for: $0) })
    }

    static func bench(
        _ capture: MicrophoneCapture, device: AudioDevice? = nil, priority: [String] = [],
        mutes: (any OtherAudioMuting)? = nil
    ) throws -> Bench {
        let watched = WatchedCapture(capture, device: device)
        let read = SlowRead()
        let pastes = PasteLog()
        let preview = PreviewModel()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = watched
        parts.recognizer = FakeRecognizer(takes: Array(repeating: "hello there", count: 400))
        parts.otherAudio = mutes ?? FakeOtherAudio(playing: nil)
        parts.focus = FakeFocus()
        parts.accessibility = read
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        parts.pressGivesWay = { false }
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(), vocabulary: VocabularyModel(),
            settings: Settings(
                microphonePriority: priority, mutesOtherAudio: mutes != nil,
                locale: Locale(identifier: "en_US"), saveAudio: false, learnFromFixes: false,
                usesScreenWords: false), parts: parts)
        let place = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let store = try TakeStore(directory: place, custody: InMemoryKeyCustody())
        coordinator.store = store
        return Bench(
            coordinator: coordinator, capture: watched, read: read, store: store, preview: preview)
    }

    static func press(_ bench: Bench, reads: Int, first: Bool) -> Take {
        TakeCoordinator.opensFirst = first
        bench.read.lasts(reads)
        let take = Take(pressed: hostNow())
        bench.coordinator.hotkeyEvent(.down)
        return take
    }

    static func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    static func finish(_ take: Take, _ bench: Bench, event: HotkeyEvent = .up) async -> Take {
        var take = take
        take.released = hostNow()
        bench.coordinator.hotkeyEvent(event)
        if !(await eventually { !bench.coordinator.hasTakeInFlight }) {
            say("BENCH never came to rest, pill \(bench.preview.phase)")
        }
        await pause(300)
        take.runs = bench.capture.take()
        return take
    }

    static func jump(_ heard: Heard) -> Double {
        var worst = 0.0
        for (before, after) in zip(heard.buffers, heard.buffers.dropFirst()) {
            worst = max(worst, abs(after.start - before.end))
        }
        return worst * 1000
    }

    static func signal(_ heard: Heard) -> Signal {
        let samples = heard.buffers.flatMap(\.samples)
        guard samples.count > 1_000 else { return Signal() }
        var steps: [Float] = []
        for index in 1..<samples.count { steps.append(samples[index] - samples[index - 1]) }
        let slope = steps.sorted()[steps.count / 2]
        let wraps = steps.indices.filter { steps[$0] < -0.02 }
        var found = Signal(slope: slope)
        for sample in samples { found.loudest = max(found.loudest, abs(sample)) }
        for index in stride(from: 400, to: samples.count - 400, by: 80) {
            if wraps.contains(where: { abs($0 - index) < 500 }) { continue }
            let rise = samples[index + 80] - samples[index]
            if abs(rise - 80 * slope) > 0.002 { found.breaks += 1 }
        }
        return found
    }

    static func middle(_ values: [Double]) -> String {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return "none" }
        return String(format: "%.1f / %.1f", sorted[sorted.count / 2], sorted[sorted.count - 1])
    }

    static func show(_ label: String, _ takes: [Take]) {
        var asked: [Double] = []
        var opened: [Double] = []
        var arrived: [Double] = []
        var starts: [Double] = []
        var past: [Double] = []
        var jumps: [Double] = []
        var silent = 0
        for take in takes {
            guard let run = take.runs.last else { continue }
            asked.append((run.asked - take.pressed) * 1000)
            if let at = run.opened { opened.append((at - take.pressed) * 1000) }
            jumps.append(jump(run))
            guard let first = run.buffers.first, let last = run.buffers.last else {
                silent += 1
                continue
            }
            arrived.append((first.arrived - take.pressed) * 1000)
            starts.append((first.start - take.pressed) * 1000)
            past.append((last.end - take.released) * 1000)
        }
        let errors = Set(takes.flatMap(\.runs).compactMap(\.error))
        say(
            "BENCH \(label): median / worst ms after the press: asked \(middle(asked)), open \(middle(opened)), first buffer in hand \(middle(arrived)), audio starts \(middle(starts))"
        )
        say(
            "BENCH \(label): audio past release \(middle(past)), jump in time \(middle(jumps)), takes \(takes.count), openings \(takes.map(\.runs.count)), without audio \(silent), errors \(errors)"
        )
    }

    static func isRunning(_ device: AudioDevice) -> Bool {
        AudioDevices.isRunningSomewhere(device.id)
    }

    static func order(_ first: Bool) -> String {
        first ? "microphone first" : "microphone after the read"
    }

    static func aggregate(over uid: String) async -> AudioDevice? {
        let own = "bench-\(UUID().uuidString)"
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Bench Input", kAudioAggregateDeviceUIDKey: own,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr else {
            say("BENCH aggregate not made \(status)")
            return nil
        }
        await pause(500)
        return AudioDevices.inputs().first { $0.uid == own }
    }

    @Test func realMicrophone() async throws {
        let inputs = AudioDevices.inputs()
        say(
            "BENCH microphone grant \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue), inputs \(inputs.map { "\($0.name) \($0.transport)" })"
        )
        guard let device = AudioDevices.pick(priority: []) else { return say("BENCH no input") }
        let bench = try Self.bench(Self.real())
        for reads in [0, 5] {
            for ready in [false, true] {
                var takes: [Bool: [Take]] = [:]
                for round in 0..<7 {
                    for first in round.isMultiple(of: 2) ? [false, true] : [true, false] {
                        if ready {
                            await bench.capture.warm(device)
                            await Self.pause(1_200)
                        }
                        let take = Self.press(bench, reads: reads, first: first)
                        await Self.pause(500)
                        takes[first, default: []].append(await Self.finish(take, bench))
                        await bench.capture.warm(nil)
                    }
                }
                for first in [false, true] {
                    Self.show(
                        "real input, \(ready ? "kept open" : "closed before"), read of \(reads * 200) ms, \(Self.order(first))",
                        takes[first] ?? [])
                }
            }
        }
        say("BENCH real input still running: \(Self.isRunning(device))")
        for first in [false, true] {
            await Self.ends(bench, device, first: first)
            await Self.overlapping(bench, device, first: first)
            await Self.absent(bench, first: first)
            try await Self.vanish(over: device, first: first)
        }
    }

    static func ends(_ bench: Bench, _ device: AudioDevice, first: Bool) async {
        for name in ["quick press and release", "escape", "tap that becomes a lock"] {
            var takes: [Take] = []
            var running = 0
            for _ in 0..<4 {
                let take = press(bench, reads: 3, first: first)
                switch name {
                case "escape": takes.append(await finish(take, bench, event: .escape))
                case "quick press and release": takes.append(await finish(take, bench))
                default:
                    bench.coordinator.hotkeyEvent(.lock)
                    await pause(600)
                    takes.append(await finish(take, bench, event: .escape))
                }
                if isRunning(device) { running += 1 }
            }
            show("\(name), read of 600 ms, \(order(first))", takes)
            say("BENCH \(name), \(order(first)): input left running \(running) of 4")
        }
    }

    static func overlapping(_ bench: Bench, _ device: AudioDevice, first: Bool) async {
        var seconds: [Take] = []
        var waits: [Double] = []
        for _ in 0..<4 {
            _ = press(bench, reads: 3, first: first)
            await pause(500)
            bench.coordinator.hotkeyEvent(.up)
            let second = press(bench, reads: 3, first: first)
            await pause(500)
            let take = await finish(second, bench)
            if take.runs.count == 2, let stopped = take.runs[0].stopped {
                waits.append((take.runs[1].asked - stopped) * 1000)
            }
            seconds.append(take)
        }
        show("second of two overlapping takes, \(order(first))", seconds)
        say(
            "BENCH overlapping takes, \(order(first)): second asked after the first let go \(waits.map { String(format: "%.1f", $0) }) ms, input left running \(isRunning(device))"
        )
    }

    static func absent(_ bench: Bench, first: Bool) async {
        bench.capture.openFirst(
            AudioDevice(id: 999_999, uid: "gone", name: "Gone", isDefault: false, transport: .usb))
        let take = press(bench, reads: 3, first: first)
        await pause(500)
        say("BENCH a device that is not there, \(order(first)): pill \(bench.preview.phase)")
        show("a device that is not there, \(order(first))", [await finish(take, bench)])
    }

    static func vanish(over device: AudioDevice, first: Bool) async throws {
        guard let made = await aggregate(over: device.uid) else { return }
        let bench = try Self.bench(real(), priority: [made.uid])
        let id = made.id
        bench.read.meanwhile {
            usleep(300_000)
            AudioHardwareDestroyAggregateDevice(id)
        }
        let take = press(bench, reads: 5, first: first)
        await pause(500)
        let name = "a device that disappears during the read, \(order(first))"
        say("BENCH \(name): pill \(bench.preview.phase)")
        show(name, [await finish(take, bench)])
        say(
            "BENCH \(name): input left running \(isRunning(device)), stored \((try? bench.store.takes(limit: 5).count) ?? -1)"
        )
        let next = press(bench, reads: 0, first: first)
        await pause(500)
        show("the take after it, \(order(first))", [await finish(next, bench)])
    }

    @Test func knownSignal() async throws {
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let node = RampSource(period: Int(rate)).node(format)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        defer { engine.stop() }
        await Self.pause(1_000)
        guard let own = OtherAudioMuter.processes().first(where: { $0.pid == getpid() }) else {
            return say("BENCH known signal: this process has no audio object")
        }
        let object = own.object
        let device = AudioDevice(
            id: 1, uid: "own-output", name: "Own output", isDefault: true, transport: .virtual)
        let bench = try Self.bench(
            Self.real(opening: { _ throws(CaptureError) in try ProcessTap(processes: [object]) }),
            device: device)
        for reads in [0, 5, 19] {
            for ready in [false, true] {
                for first in [false, true] {
                    var takes: [Take] = []
                    var signals: [Signal] = []
                    for _ in 0..<(reads == 19 ? 2 : 4) {
                        if ready {
                            await bench.capture.warm(device)
                            await Self.pause(1_500)
                        }
                        let pressed = Self.press(bench, reads: reads, first: first)
                        await Self.pause(700)
                        let take = await Self.finish(pressed, bench)
                        await bench.capture.warm(nil)
                        if let run = take.runs.last { signals.append(Self.signal(run)) }
                        takes.append(take)
                    }
                    let label =
                        "known signal, \(ready ? "kept open" : "closed before"), read of \(reads * 200) ms, \(Self.order(first))"
                    Self.show(label, takes)
                    say(
                        "BENCH \(label): breaks \(signals.map(\.breaks)), loudest \(signals.map(\.loudest)), slope \(signals.map(\.slope))"
                    )
                }
            }
        }
    }

    static func players(_ count: Int) throws -> [Process] {
        let file = folder.appending(path: "tone.wav")
        if !FileManager.default.fileExists(atPath: file.path) {
            let format = try #require(
                AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
            let frames = 48_000 * 300
            let pcm = try #require(
                AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
            pcm.frameLength = AVAudioFrameCount(frames)
            let data = try #require(pcm.floatChannelData?[0])
            for index in 0..<frames { data[index] = 0.01 * Float(sin(Double(index) * 0.05)) }
            let out = try AVAudioFile(forWriting: file, settings: format.settings)
            try out.write(from: pcm)
        }
        return try (0..<count).map { _ in
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/afplay")
            child.arguments = [file.path]
            try child.run()
            return child
        }
    }

    @Test func muting() async throws {
        guard let device = AudioDevices.pick(priority: []) else { return say("BENCH no input") }
        var playing: [Process] = []
        defer { for child in playing { child.terminate() } }
        for wanted in [1, 60] {
            playing += try Self.players(wanted - playing.count)
            await Self.pause(3_000)
            let processes = OtherAudioMuter.processes()
            let label =
                "\(processes.count) audio processes, \(processes.count(where: \.isPlaying)) playing"
            let muter = OtherAudioMuter()
            var presses: [Double] = []
            var scans: [Double] = []
            var route: OutputRoute?
            for _ in 0..<20 {
                presses.append(
                    ms { route = muter.muteIfAudible(sparing: [], calls: Set(CallApps.calls.keys)) }
                )
                await Self.pause(120)
                if route != nil { muter.unmute() }
                scans.append(ms { _ = OtherAudioMuter.processes() })
                await Self.pause(60)
            }
            report(
                "muteIfAudible at the press, \(label), route \(String(describing: route))", presses)
            report("the scan it leaves to its queue, \(label)", scans)
            for reads in [0, 3] {
                var takes: [Int: [Take]] = [:]
                let quiet = try Self.bench(Self.real())
                let muting = try Self.bench(Self.real(), mutes: OtherAudioMuter())
                for round in 0..<6 {
                    for turn in 0..<4 {
                        let way = (turn + round) % 4
                        let bench = way >= 2 ? muting : quiet
                        let take = Self.press(bench, reads: reads, first: way % 2 == 1)
                        await Self.pause(500)
                        takes[way, default: []].append(await Self.finish(take, bench))
                    }
                }
                for way in 0..<4 {
                    Self.show(
                        "mute \(way >= 2 ? "on" : "off"), \(label), read of \(reads * 200) ms, \(Self.order(way % 2 == 1))",
                        takes[way] ?? [])
                }
            }
        }
        say("BENCH after muting: input still running \(Self.isRunning(device))")
    }
}
