import AVFAudio
import AppKit
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazRemote
import AwaazSpeech
import AwaazStore
import Darwin
import Foundation
import Observation
import QuartzCore
import Synchronization

@MainActor
@Observable
final class BenchSwitch {
    static let shared = BenchSwitch()
    var hidden = false
    var still = false
    var floor = false
    var layer = false
    var mainSeen = false
}

@MainActor
final class BenchControl: NSObject {
    nonisolated static let name = Notification.Name("\(E2EMode.bundleID).bench")
    nonisolated static let pacedFlag = "--e2e-paced"
    nonisolated static let realFlag = "--e2e-real"
    nonisolated static let heavyFlag = "--e2e-heavy"

    nonisolated static var paced: Bool { CommandLine.arguments.contains(pacedFlag) }
    nonisolated static var real: Bool { CommandLine.arguments.contains(realFlag) }
    nonisolated static var speech: URL? {
        AppState.benchArgument(after: "--e2e-speech").map { URL(filePath: $0) }
    }

    nonisolated static let age: Double =
        AppState.benchArgument(after: "--e2e-age").flatMap(Double.init) ?? 0
    nonisolated static var aged: Bool { age > 0 }

    static var shared: BenchControl?
    static weak var item: AwaazStatusItem?

    private let app: AppState
    private var turns = 0
    private var woke = 0.0
    private var worst = 0.0
    private var long = 0
    private var talking: Task<Void, Never>?

    static func start(_ app: AppState) {
        guard E2EMode.isActive, shared == nil else { return }
        shared = BenchControl(app)
    }

    private init(_ app: AppState) {
        self.app = app
        super.init()
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.afterWaiting.rawValue, true, 0
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.turns += 1
                self?.woke = CACurrentMediaTime()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let resting = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 4_000_000
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.rests() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), resting, .commonModes)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(heard(_:)), name: Self.name, object: nil,
            suspensionBehavior: .deliverImmediately)
        NotificationCenter.default.addObserver(
            self, selector: #selector(seen(_:)),
            name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        Self.note("control")
    }

    private func rests() {
        guard woke > 0 else { return }
        let busy = (CACurrentMediaTime() - woke) * 1000
        woke = 0
        worst = max(worst, busy)
        if busy > 16.7 { long += 1 }
    }

    private static let people = [
        "Tamsin Halloway", "Odile Marchetti", "Bram Okonjo", "Wren Castellan", "Ivo Lindqvist",
        "Juno Abernathy",
    ]
    private static let said = [
        "We should ship the panel before the end of the week, because the notes depend on it.",
        "That works for me.",
        "The garden map still needs a legend, and nobody has checked the scale since spring.",
        "Can you send the draft before lunch?",
        "I will move the kettle order to the second list and tell the shed about it today.",
    ]

    private func fill(meet: Bool) async {
        let began = Date.now.addingTimeInterval(-Self.age)
        let count = Int(Self.age / 4.5)
        let signals = app.meetings.meet
        if meet {
            signals.receive(.roster(names: Self.people, code: "abc-defg-hij"), call: 1)
        }
        for first in stride(from: 0, to: count, by: 20) {
            let changed = signals.changed
            signals.changed = nil
            var lines: [HeardLine] = []
            for index in first..<min(first + 20, count) {
                let start = Double(index) * 4.5
                let isYou = index % 5 == 3
                let name = Self.people[(index / 2) % Self.people.count]
                if meet, !isYou {
                    let ms = Int64((began.timeIntervalSince1970 + start) * 1000)
                    signals.receive(.speaking(name: name, start: ms + 200), call: 1)
                    signals.receive(.stopped(name: name, end: ms + 1900), call: 1)
                    signals.receive(.speaking(name: name, start: ms + 2300), call: 1)
                    signals.receive(.stopped(name: name, end: ms + 4200), call: 1)
                }
                let text = Self.said[index % Self.said.count]
                let words = text.split(separator: " ")
                lines.append(
                    HeardLine(
                        track: isYou ? .you : .call, start: start, end: start + 4,
                        words: words.enumerated().map {
                            HeardLine.Word(
                                text: String($1), start: start + Double($0) * 0.25,
                                end: start + Double($0) * 0.25 + 0.2)
                        }, text: text, level: 0.3, phrase: 1_000_000 + index))
            }
            signals.changed = changed
            await app.meetings.benchStore(lines)
        }
        Self.note("filled \(count) rows \(app.meetings.excerpt.rows.count)")
        if meet { talk() }
    }

    private func talk() {
        talking?.cancel()
        talking = Task { [weak self] in
            var turn = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, case .recording = app.meetings.phase else { return }
                let now = Int64(Date.now.timeIntervalSince1970 * 1000)
                let name = Self.people[(turn / 2) % Self.people.count]
                app.meetings.meet.receive(
                    turn % 2 == 0
                        ? .speaking(name: name, start: now) : .stopped(name: name, end: now),
                    call: 1)
                turn += 1
            }
        }
    }

    private func scrollUp() {
        for window in NSApplication.shared.windows where window is MeetingWindow {
            guard let view = window.contentView, let scroll = Self.scroll(in: view),
                let pin = Self.pin(in: scroll)
            else { continue }
            pin.wheeled(by: 120)
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: max(clip.bounds.origin.y - 300, 0)))
            scroll.reflectScrolledClipView(clip)
        }
    }

    private static func scroll(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(scroll(in:)).first
    }

    private static func pin(in view: NSView) -> OverlayScroller.Pin? {
        if let pin = view as? OverlayScroller.Pin { return pin }
        return view.subviews.lazy.compactMap(pin(in:)).first
    }

    @objc private func seen(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            window.identifier?.rawValue == WindowID.main
        else { return }
        let seen = window.occlusionState.contains(.visible)
        if BenchSwitch.shared.mainSeen != seen { BenchSwitch.shared.mainSeen = seen }
    }

    @objc nonisolated private func heard(_ notification: Notification) {
        guard let text = notification.object as? String else { return }
        MainActor.assumeIsolated { run(text) }
    }

    private func run(_ text: String) {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        let rest = parts.count > 1 ? parts[1] : ""
        switch parts.first {
        case "mark": mark(rest)
        case "page": app.openWindow(on: Page(rawValue: rest) ?? .today)
        case "close": main?.close()
        case "fix":
            let on = Set(rest.split(separator: "+"))
            BenchSwitch.shared.hidden = on.contains("hidden")
            BenchSwitch.shared.still = on.contains("still")
            BenchSwitch.shared.floor = on.contains("floor")
            BenchSwitch.shared.layer = on.contains("layer")
        case "words": PacedRecognizer.script.withLock { $0 = (Int(rest) ?? 0, false) }
        case "talk": PacedRecognizer.script.withLock { $0 = (Int(rest) ?? 0, true) }
        case "mini": main?.miniaturize(nil)
        case "hide": NSApplication.shared.hide(nil)
        case "unhide": NSApplication.shared.unhideWithoutActivation()
        case "record":
            Task { await app.record(CallApp(bundleID: MeetingFixture.bundleID, name: "Parley")) }
        case "stop": Task { await app.stopRecording() }
        case "panel": Self.item?.benchPanel()
        case "fill": Task { await fill(meet: rest == "meet") }
        case "scrollup": scrollUp()
        case "call":
            if let id = app.meetings.recording?.id { app.openMeeting(id) }
        case "windows":
            let list = NSApplication.shared.windows.filter(\.isVisible).map {
                "\(type(of: $0)) \(Int($0.frame.width))x\(Int($0.frame.height)) seen \($0.occlusionState.contains(.visible))"
            }
            Self.note("windows \(rest): \(list.joined(separator: " | "))")
        default: Self.note("unknown \(text)")
        }
    }

    private var main: NSWindow? {
        NSApplication.shared.windows.first { $0.identifier?.rawValue == WindowID.main }
    }

    private func mark(_ label: String) {
        var info = rusage_info_v6()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        let cpu =
            Double(info.ri_user_time + info.ri_system_time) * Double(base.numer)
            / Double(base.denom) / 1e6
        let main = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
        Self.note(
            "mark \(label) cpu=\(cpu) main=\(main) turns=\(turns) idlewakes=\(info.ri_pkg_idle_wkups) wakes=\(info.ri_interrupt_wkups) instr=\(info.ri_instructions) foot=\(info.ri_phys_footprint) written=\(info.ri_diskio_byteswritten) lines=\(app.meetings.linesStored) worst=\(worst) long=\(long) rows=\(app.meetings.excerpt.rows.count) kept=\(app.meetings.speakersKept)"
        )
        worst = 0
        long = 0
    }

    nonisolated static func note(_ line: String) {
        guard let root = E2EMode.root else { return }
        let now = CACurrentMediaTime() * 1000
        let text = "\(String(format: "%.1f", now)) \(line)\n"
        let file = open(
            root.appending(path: "bench.txt").path(percentEncoded: false),
            O_CREAT | O_APPEND | O_WRONLY, 0o644)
        guard file >= 0 else { return }
        _ = text.withCString { write(file, $0, strlen($0)) }
        close(file)
    }

    static func seedHeavy(_ store: TakeStore) {
        guard
            let sizes = AppState.benchArgument(after: heavyFlag)?.split(separator: ",").compactMap({
                Int($0)
            }),
            sizes.count == 3
        else { return }
        let words = [
            "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell", "them",
            "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch",
        ]
        func said(_ seed: Int, _ count: Int) -> String {
            (0..<count).map { words[(seed * 7 + $0 * 5 + $0 / 19) % words.count] }
                .joined(separator: " ")
        }
        let apps = [E2EFixture.notes, E2EFixture.mail, E2EFixture.safari, E2EFixture.messages]
        let began = ContinuousClock.now
        do {
            for index in 0..<sizes[0] {
                let app = apps[index % apps.count]
                let text = said(index, 12 + index % 40)
                let start = Date.now.addingTimeInterval(-Double(index) * 1700 - 600)
                try store.save(
                    TakeRecord(
                        id: UUID(), startedAt: start, durationMs: 9000, rawText: text,
                        finalText: text, mode: .dictate, appBundleID: app.bundleID,
                        appName: app.name, windowTitle: nil,
                        receipt: Receipt(
                            appName: app.name, bundleID: app.bundleID, text: text,
                            insertedAt: start.addingTimeInterval(9)),
                        levels: E2EFixture.levels(seconds: 9, seed: index),
                        microphone: "Desk microphone", microphoneTransport: "usb"),
                    audioData: nil)
            }
            var line: Int64 = 1_000_000
            for index in 0..<sizes[1] {
                let start = Date.now.addingTimeInterval(-Double(index) * 86_400 / 3 - 7200)
                let voices = (1...4).map {
                    MeetingSpeakerRecord(id: UUID(), label: $0, name: $0 == 1 ? "You" : nil)
                }
                let lines = (0..<sizes[2]).map { row in
                    line += 1
                    return MeetingLineRecord(
                        id: line, track: row % 4 == 0 ? .you : .call,
                        speakerID: voices[row % 4].id, start: Double(row) * 4,
                        end: Double(row) * 4 + 3, heard: said(row + index, 11),
                        text: said(row + index, 11))
                }
                try store.restore(
                    StoredMeeting(
                        meeting: MeetingRecord(
                            id: UUID(), startedAt: start,
                            endedAt: start.addingTimeInterval(Double(sizes[2]) * 4),
                            appBundleID: E2EFixture.safari.bundleID,
                            appName: E2EFixture.safari.name, state: .ready, locale: "en_US"),
                        speakers: voices, lines: lines, names: [], marks: []))
            }
        } catch {
            note("heavy seed failed \(error)")
        }
        note("heavy seeded \(sizes) in \(ContinuousClock.now - began)")
    }
}

nonisolated final class PacedAudio: AudioCapturing {
    private let playing = Mutex<Task<Void, Never>?>(nil)
    private let offset: Double
    private let loudness: Float

    init(offset: Double = 0, loudness: Float = 0.3) {
        self.offset = offset
        self.loudness = loudness
    }

    private static let samples: [Float] = {
        guard let url = BenchControl.speech, let file = try? AVAudioFile(forReading: url),
            let whole = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
            (try? file.read(into: whole)) != nil, let data = whole.floatChannelData
        else {
            return (0..<(16_000 * 30)).map { index in
                index / 1600 % 23 > 18 ? 0 : 0.3 * sin(Float(index % 16_000) * 0.17)
            }
        }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(whole.frameLength)))
    }()

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        let (stream, sink) = AsyncStream<CapturedBuffer>.makeStream()
        let samples = Self.samples
        let first = Int(offset * 16_000)
        let gain = loudness / 0.3
        let task = Task.detached(priority: .userInitiated) {
            let began = ContinuousClock.now
            let host = mach_absolute_time()
            var index = 0
            while !Task.isCancelled {
                try? await Task.sleep(
                    until: began + .milliseconds(20 * (index + 1)), clock: .continuous)
                guard
                    let buffer = AVAudioPCMBuffer(
                        pcmFormat: CaptureStream.format, frameCapacity: 320),
                    let data = buffer.floatChannelData
                else { return }
                buffer.frameLength = 320
                let from = first + index * 320
                for frame in 0..<320 {
                    data[0][frame] = gain * samples[(from + frame) % samples.count]
                }
                sink.yield(
                    CapturedBuffer(
                        buffer: buffer,
                        time: AVAudioTime(
                            hostTime: host
                                + AVAudioTime.hostTime(forSeconds: Double(index) * 0.02)),
                        level: AudioLevel(measuring: buffer)))
                index += 1
            }
        }
        sink.onTermination = { _ in task.cancel() }
        playing.withLock { $0 = task }
        let open = sink
        ending.withLock { $0 = { open.finish() } }
        return stream
    }

    private let ending = Mutex<(@Sendable () -> Void)?>(nil)

    @discardableResult
    func stop() async -> CaptureSummary? {
        playing.withLock {
            $0?.cancel()
            $0 = nil
        }
        ending.withLock {
            $0?()
            $0 = nil
        }
        return CaptureSummary(device: ToneCapture.device)
    }
}

nonisolated struct PacedTrack: TrackCapturing {
    let audio: PacedAudio

    func start() async throws -> AsyncStream<CapturedBuffer> { try await audio.start(device: nil) }

    func stop() async { _ = await audio.stop() }
}

nonisolated final class PacedRecognizer: SpeechRecognizing {
    private struct State {
        var said: [String] = []
        var fed = 0
        var updates: AsyncThrowingStream<AwaazSpeech.TranscriptUpdate, any Error>.Continuation?
    }

    private static let words = [
        "please", "move", "the", "garden", "meeting", "to", "Friday", "and", "tell", "the", "group",
        "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch.",
    ]
    private let state = Mutex(State())
    static let script = Mutex<(words: Int, talks: Bool)?>(nil)

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<AwaazSpeech.TranscriptUpdate, any Error> {
        let (updates, sink) = AsyncThrowingStream<AwaazSpeech.TranscriptUpdate, any Error>
            .makeStream()
        state.withLock { $0 = State(updates: sink) }
        return updates
    }

    func feed(_ buffer: CapturedBuffer) async {
        state.withLock { state in
            state.fed += 1
            if let script = Self.script.withLock({ $0 }) {
                let missing = script.words - state.said.count
                guard missing > 0 || (script.talks && state.fed % 17 == 0) else { return }
                for _ in 0..<max(missing, 1) {
                    state.said.append(Self.words[state.said.count % Self.words.count])
                }
            } else {
                guard state.fed % 17 == 0, state.fed < 1000 else { return }
                state.said.append(Self.words[state.said.count % Self.words.count])
            }
            state.updates?.yield(
                AwaazSpeech.TranscriptUpdate(
                    committed: state.said.dropLast(2).joined(separator: " "),
                    volatile: state.said.suffix(2).joined(separator: " ")))
        }
    }

    func finish() async throws -> String {
        state.withLock { state in
            state.updates?.finish()
            state.updates = nil
            return state.said.joined(separator: " ")
        }
    }

    func cancel() async {
        state.withLock { state in
            state.updates?.finish()
            state.updates = nil
        }
    }
}
