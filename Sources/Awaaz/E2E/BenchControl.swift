import AVFAudio
import AppKit
import AwaazAudio
import AwaazCore
import AwaazHotkey
import AwaazMeetings
import AwaazSpeech
import AwaazStore
import CoreAudio
import Darwin
import Foundation
import Observation
import QuartzCore
import Synchronization

nonisolated enum BenchCount {
    private static let hits = Mutex<[String: Int]>([:])

    static func hit(_ name: String) {
        guard E2EMode.isActive else { return }
        hits.withLock { $0[name, default: 0] += 1 }
    }

    static func take() -> String {
        let all = hits.withLock { hits in
            defer { hits = [:] }
            return hits
        }
        return all.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { "\($0.key.replacing(" ", with: "_")):\($0.value)" }.joined(separator: ",")
    }
}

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
    nonisolated static let liveFlag = "--e2e-live-watch"

    nonisolated static var live: Bool { CommandLine.arguments.contains(liveFlag) }
    nonisolated static var calendarSize: (calendars: Int, events: Int)? {
        let sizes = AppState.benchArgument(after: "--e2e-calendar-size")?.split(separator: ",")
            .compactMap { Int($0) }
        guard let sizes, sizes.count == 2 else { return nil }
        return (sizes[0], sizes[1])
    }

    nonisolated static var paced: Bool { CommandLine.arguments.contains(pacedFlag) }
    nonisolated static var real: Bool { CommandLine.arguments.contains(realFlag) }
    nonisolated static var speech: URL? {
        AppState.benchArgument(after: "--e2e-speech").map { URL(filePath: $0) }
    }

    static var shared: BenchControl?
    static weak var item: AwaazStatusItem?

    private let app: AppState
    private var turns = 0
    private var turnBegan = CACurrentMediaTime()
    private var longest = 0.0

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
                self?.turnBegan = CACurrentMediaTime()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let sleeps = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.longest = max(self.longest, CACurrentMediaTime() - self.turnBegan)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), sleeps, .commonModes)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(heard(_:)), name: Self.name, object: nil,
            suspensionBehavior: .deliverImmediately)
        NotificationCenter.default.addObserver(
            self, selector: #selector(seen(_:)),
            name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        Self.note("control")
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
        case "windows":
            let list = NSApplication.shared.windows.filter(\.isVisible).map {
                "\(type(of: $0)) \(Int($0.frame.width))x\(Int($0.frame.height)) seen \($0.occlusionState.contains(.visible))"
            }
            Self.note("windows \(rest): \(list.joined(separator: " | "))")
        default: more(parts.first ?? "", rest)
        }
    }

    private func more(_ name: String, _ rest: String) {
        switch name {
        case "front":
            NSApplication.shared.activate()
            main?.makeKeyAndOrderFront(nil)
        case "back": NSApplication.shared.deactivate()
        case "unmini": main?.deminiaturize(nil)
        case "tab": app.defaults.set(rest, forKey: SettingsKey.settingsTab)
        case "meeting": if let id = app.transcripts.rows.first?.id { app.openMeeting(id) }
        case "dict": growDictionary(to: Int(rest) ?? 0)
        case "dquery": app.vocabulary.query = rest
        case "dsort": app.vocabulary.filter = rest == "all" ? .all : .words
        case "mquery": app.transcripts.query = rest
        case "tquery": app.history.query = rest
        case "long": long(Int(rest) ?? 0)
        case "summary": summaries()
        case "toggle": toggle(rest)
        case "resize": resize(Int(rest) ?? 20)
        case "click": click(rest)
        case "demo": demo(rest)
        case "onboarding": app.showPermissions()
        case "onboarded":
            NSApplication.shared.windows.first { $0 is OnboardingWindow }?.close()
        case "saved":
            app.meetings.saved?(SavedMeeting(id: UUID(), duration: 1860, marks: 2))
        case "calendar": app.calendars.readAgain()
        case "sleep":
            for name in [
                NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
            ] {
                NSWorkspace.shared.notificationCenter.post(name: name, object: nil)
            }
        case "watchdog": HangWatchdog.shared.start()
        case "keys": keys(Int(rest) ?? 0)
        case "audio": audio()
        case "menu":
            let parts = rest.split(separator: " ").map(String.init)
            let seconds = Double(parts.first ?? "1") ?? 1
            let label = parts.last ?? "m"
            let half = Timer(timeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated { self.mark("\(label)-b") }
            }
            let close = Timer(timeInterval: seconds - 0.5, repeats: false) { _ in
                MainActor.assumeIsolated { self.mark("\(label)-e") }
            }
            if seconds > 3 {
                RunLoop.main.add(half, forMode: .common)
                RunLoop.main.add(close, forMode: .common)
            }
            Self.item?.benchMenu(seconds) { opened in
                Self.note("menu \(label) opened in \(opened) ms")
            }
        default: Self.note("unknown \(name)")
        }
    }

    private func timed(_ work: () -> Void) -> Double {
        let began = CACurrentMediaTime()
        work()
        return (CACurrentMediaTime() - began) * 1000
    }

    private static func spread(_ all: [Double]) -> String {
        let sorted = all.sorted()
        return String(
            format: "median %.3f ms, worst %.3f ms", sorted[sorted.count / 2], sorted.last ?? 0)
    }

    private func growDictionary(to count: Int) {
        guard let store = app.vocabulary.store else { return }
        let have = app.vocabulary.wordCount
        do {
            for index in have..<max(count, have) {
                if index % 3 == 0 {
                    try store.addWord("Name\(index)")
                } else {
                    try store.setReplacement(
                        Replacement(spoken: "word \(index)", written: "Word \(index)"))
                }
            }
        } catch {
            Self.note("dictionary failed \(error)")
        }
        let reloads = (0..<5).map { _ in timed { app.vocabulary.reload() } }
        Self.note("BENCH dictionary of \(app.vocabulary.wordCount): reload \(Self.spread(reloads))")
        Self.note("grown \(count)")
    }

    private static func said(_ count: Int, _ seed: Int = 0) -> String {
        let words = [
            "please", "move", "the", "garden", "meeting", "to", "Friday", "and", "tell", "them",
            "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch.",
            "Well,", "I", "(maybe)", "said", "so,", "twice",
        ]
        return (0..<count).map { words[($0 * 7 + seed * 3 + $0 / 19) % words.count] }
            .joined(separator: " ")
    }

    private func long(_ count: Int) {
        guard let store = app.history.store else { return }
        let text = Self.said(count)
        try? store.save(
            TakeRecord(
                id: UUID(), startedAt: .now, durationMs: count * 400, rawText: text,
                finalText: text, mode: .dictate, appBundleID: E2EFixture.notes.bundleID,
                appName: E2EFixture.notes.name, windowTitle: nil,
                receipt: Receipt(
                    appName: E2EFixture.notes.name, bundleID: E2EFixture.notes.bundleID,
                    text: text, insertedAt: .now),
                levels: E2EFixture.levels(seconds: 9, seed: count), microphone: "Desk microphone",
                microphoneTransport: "usb"),
            audioData: nil)
        app.history.reload()
        Self.note("long \(count) stored")
    }

    private func summaries() {
        for count in [8, 30, 75, 150, 300, 600, 1500, 3000, 6000] {
            let text = Self.said(count)
            var now = ""
            var then = ""
            let rounds = count > 1000 ? 3 : 7
            let present = (0..<rounds).map { _ in
                timed {
                    now = LastTakeSummary.firstLine(of: text, fits: LastTakeSummary.fitsTheMenu)
                }
            }
            let forward = (0..<rounds).map { _ in timed { then = Self.forward(text) } }
            Self.note(
                "BENCH menu's last take line, \(count) words, \(text.count) letters: present "
                    + "\(Self.spread(present)); candidate \(Self.spread(forward)); same \(now == then)"
            )
        }
        var same = 0
        for seed in 0..<400 {
            let text = Self.said(1 + seed % 40, seed)
            if LastTakeSummary.firstLine(of: text, fits: LastTakeSummary.fitsTheMenu)
                == Self.forward(text)
            {
                same += 1
            }
        }
        Self.note("BENCH menu's last take line, candidate equal on \(same) of 400 texts")
        Self.note("summarised")
    }

    private static func forward(_ text: String) -> String {
        func trimmed(_ cut: Substring) -> String {
            var cut = cut
            while let last = cut.last, last.isWhitespace || last.isPunctuation { cut.removeLast() }
            return String(cut)
        }
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        let fits = LastTakeSummary.fitsTheMenu
        if line.utf8.count < 400, fits(line) { return line }
        let words = line.split(separator: " ")
        var best: String?
        for count in 1..<max(words.count, 2) {
            let cut = trimmed(words.prefix(count).joined(separator: " ")[...]) + "..."
            guard fits(cut) else { break }
            best = cut
        }
        if let best { return best }
        var cut = String(words.first ?? "")
        while !cut.isEmpty {
            cut.removeLast()
            if fits(trimmed(cut[...]) + "...") { return trimmed(cut[...]) + "..." }
        }
        return "..."
    }

    private func toggle(_ name: String) {
        switch name {
        case "microphone": app.settings.keepsMicrophoneReadyAfterTakes.toggle()
        case "fixes": app.settings.learnFromFixes.toggle()
        case "screen": app.settings.usesScreenWords.toggle()
        case "rule":
            let key = "us.zoom.xos"
            app.settings.callRules[key] = app.settings.callRules[key] == .never ? .ask : .never
        case "day": app.settings.saveAudio.toggle()
        default: app.isPaused.toggle()
        }
    }

    private func resize(_ steps: Int) {
        guard let main else { return Self.note("no window to resize") }
        let first = main.frame
        let costs = (0..<steps).map { step in
            timed {
                var frame = first
                frame.size.width -= CGFloat(step % 20) * 6
                main.setFrame(frame, display: true)
                main.contentView?.layoutSubtreeIfNeeded()
                main.displayIfNeeded()
                CATransaction.flush()
            }
        }
        main.setFrame(first, display: true)
        Self.note("BENCH resize step on \(app.page.rawValue): \(Self.spread(costs))")
        Self.note("resized")
    }

    private func click(_ place: String) {
        let parts = place.split(separator: " ").compactMap { Double($0) }
        guard let main, parts.count == 2 else { return }
        let point = NSPoint(
            x: main.frame.width * parts[0], y: main.frame.height * (1 - parts[1]))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: main.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1)
            else { continue }
            NSApplication.shared.postEvent(event, atStart: false)
        }
    }

    private func demo(_ name: String) {
        guard let demo = PreviewDemo(rawValue: name) else {
            app.preview.phase = .idle
            app.preview.autoHides = true
            return
        }
        app.preview.autoHides = false
        demo.apply(to: app.preview)
    }

    private func keys(_ count: Int) {
        let monitor = HotkeyMonitor(hotkey: .fnGlobe, keys: PersonKeys())
        let cost = (0..<5).map { _ in timed { monitor.benchEvents(count) } }
        Self.note(
            "BENCH the tap's own work on \(count) modifier changes: \(Self.spread(cost)), "
                + "event access \(CGPreflightListenEventAccess()), trusted \(AXIsProcessTrusted())")
        Self.note("keyed")
    }

    private func audio() {
        let reads = (0..<20).map { _ in timed { _ = OtherAudioMuter.playingApps() } }
        let lists = (0..<20).map { _ in timed { _ = AudioDevices.inputs() } }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        Self.note(
            "BENCH audio, \(size / 4) audio processes, \(AudioDevices.inputs().count) inputs: "
                + "process list \(Self.spread(reads)); inputs \(Self.spread(lists))")
        Self.note("heard audio")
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
            "mark \(label) cpu=\(cpu) main=\(main) turns=\(turns) idlewakes=\(info.ri_pkg_idle_wkups) wakes=\(info.ri_interrupt_wkups) instr=\(info.ri_instructions) foot=\(info.ri_phys_footprint) written=\(info.ri_diskio_byteswritten) lines=\(app.meetings.linesStored) longest=\(longest * 1000) hits=\(BenchCount.take())"
        )
        longest = 0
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
        var updates: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation?
    }

    private static let words = [
        "please", "move", "the", "garden", "meeting", "to", "Friday", "and", "tell", "the", "group",
        "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch.",
    ]
    private let state = Mutex(State())
    static let script = Mutex<(words: Int, talks: Bool)?>(nil)

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        let (updates, sink) = AsyncThrowingStream<TranscriptUpdate, any Error>.makeStream()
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
                TranscriptUpdate(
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
