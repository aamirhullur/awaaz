import AVFAudio
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

@Suite struct InputUseTests {
    static func recording(
        _ object: AudioObjectID, pid: pid_t, bundleID: String, app: String = "",
        isRecording: Bool = true, isPlaying: Bool = false
    ) -> AudioProcess {
        AudioProcess(
            object: object, pid: pid, bundleID: bundleID, app: app, isPlaying: isPlaying,
            isRecording: isRecording)
    }

    static func listed(
        _ object: AudioObjectID, pid: pid_t, bundleID: String, executable: String
    )
        -> AudioProcess
    {
        AudioProcess(
            object: object, pid: pid, bundleID: bundleID, executable: executable,
            isPlaying: false, isRecording: true)
    }

    static func apps(_ processes: [AudioProcess], running: Set<String> = []) -> Set<String> {
        InputUse.apps(of: processes, ownPID: 1, isRunning: running.contains)
    }

    static let softphoneAudio = listed(
        0x7FFF_0018, pid: 180, bundleID: "com.acme.softphone",
        executable: "/Library/Application Support/Acme/SoftphoneAudio")

    // ADR 0003 D200
    @Test func aHelperRecordingCountsAsItsApp() {
        let helper = Self.recording(
            11, pid: 110, bundleID: "com.google.Chrome.helper", app: "com.google.Chrome")
        #expect(Self.apps([helper]) == ["com.google.Chrome"])
    }

    @Test func aHelperIsReadAsTheAppAroundItsExecutable() throws {
        let bundles = try AppBundles()
        defer { bundles.remove() }
        try bundles.install("Google Chrome", id: "com.google.Chrome")
        let helper = Self.listed(
            11, pid: 110, bundleID: "com.google.Chrome.helper",
            executable: bundles.path(
                "Google Chrome",
                "Contents/Frameworks/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"))
        #expect(helper.app == "com.google.Chrome")
        #expect(Self.apps([helper]) == ["com.google.Chrome"])
    }

    @Test func webKitRecordingCountsAsSafari() {
        let webKit = Self.recording(12, pid: 120, bundleID: "com.apple.WebKit.GPU")
        #expect(Self.apps([webKit]) == ["com.apple.Safari"])
    }

    @Test func onlyProcessesRunningAnInputCount() {
        let zoom = Self.recording(13, pid: 130, bundleID: "us.zoom.xos", app: "us.zoom.xos")
        let music = Self.recording(
            14, pid: 140, bundleID: "com.apple.Music", app: "com.apple.Music", isRecording: false)
        #expect(Self.apps([zoom, music]) == ["us.zoom.xos"])
    }

    @Test func awaazLeavesItselfOut() {
        let awaaz = Self.recording(
            15, pid: 999, bundleID: "com.razah.awaaz", app: "com.razah.awaaz")
        #expect(InputUse.apps(of: [awaaz], ownPID: 999, isRunning: { _ in true }).isEmpty)
    }

    @Test func aProcessInNoAppIsLeftOut() {
        let coreSpeech = Self.listed(
            16, pid: 160, bundleID: "com.apple.CoreSpeech",
            executable: "/System/Library/PrivateFrameworks/CoreSpeech.framework/corespeechd")
        let nameless = Self.recording(17, pid: 170, bundleID: "")
        let avconferenced = Self.listed(
            18, pid: 180, bundleID: "com.apple.avconferenced",
            executable: "/usr/libexec/avconferenced")
        #expect(coreSpeech.app.isEmpty)
        #expect(
            Self.apps(
                [coreSpeech, nameless, avconferenced],
                running: ["com.apple.FaceTime", "com.apple.mobilephone"]
            ).isEmpty)
    }

    // ADR 0003 D208
    @Test func aProcessOutsideAnAppCountsAsTheOpenAppWithItsBundleID() {
        #expect(Self.softphoneAudio.app.isEmpty)
        #expect(
            Self.apps([Self.softphoneAudio], running: ["com.acme.softphone"])
                == ["com.acme.softphone"])
    }

    // ADR 0003 D208
    @Test func aToolWithNoOpenAppIsLeftOut() {
        let recorder = Self.listed(
            19, pid: 190, bundleID: "recorder", executable: "/usr/local/bin/recorder")
        #expect(Self.apps([recorder], running: ["com.acme.softphone"]).isEmpty)
    }

    static let emberApp = "com.example.ember"
    static let zoom = recording(0x7FFF_0013, pid: 130, bundleID: "us.zoom.xos", app: "us.zoom.xos")

    // ADR 0003 D220
    @Test func theFirstReportIsWhoIsRecordingNowAndHeardNoneOfThemStart() async {
        let use = InputUse(ownPID: 1, hal: FakeHAL([Self.zoom]).hal, isRunning: { _ in false })
        var changes = use.changes().makeAsyncIterator()
        #expect(
            await changes.next() == AudioUse(recording: ["us.zoom.xos"], unheard: ["us.zoom.xos"]))
    }

    // ADR 0003 D208
    @Test func theWatchReportsAProcessOutsideAnAppAsItsOpenApp() async {
        let use = InputUse(
            ownPID: 1, hal: FakeHAL([Self.softphoneAudio]).hal,
            isRunning: { $0 == "com.acme.softphone" })
        var changes = use.changes().makeAsyncIterator()
        #expect(await changes.next()?.recording == ["com.acme.softphone"])
    }

    static let emberHelper: AudioObjectID = 0x7FFF_0020
    static let microphone: AudioObjectID = 0x7FFF_0030

    static func ember(isRecording: Bool, isPlaying: Bool = false) -> AudioProcess {
        recording(
            emberHelper, pid: 200, bundleID: "com.example.ember.helper", app: emberApp,
            isRecording: isRecording, isPlaying: isPlaying)
    }

    final class Watching: Sendable {
        private let told = Mutex<[AudioUse]>([])
        private let watching = Mutex<Task<Void, Never>?>(nil)

        init(_ use: InputUse) {
            let changes = use.changes()
            watching.withLock {
                $0 = Task {
                    for await use in changes { self.told.withLock { $0.append(use) } }
                }
            }
        }

        var reports: [AudioUse] { told.withLock { $0 } }

        func stop() { watching.withLock { $0?.cancel() } }
    }

    enum Start: String, CaseIterable, CustomTestStringConvertible {
        case processRunsInput, processRunsIO, processInputDevicesChange, microphoneRunsSomewhere

        var signal: HAL.Signal {
            switch self {
            case .processRunsInput:
                HAL.Signal(
                    object: InputUseTests.emberHelper,
                    selector: kAudioProcessPropertyIsRunningInput)
            case .processRunsIO:
                HAL.Signal(
                    object: InputUseTests.emberHelper, selector: kAudioProcessPropertyIsRunning)
            case .processInputDevicesChange:
                HAL.Signal(
                    object: InputUseTests.emberHelper, selector: kAudioProcessPropertyDevices,
                    scope: kAudioObjectPropertyScopeInput)
            case .microphoneRunsSomewhere:
                HAL.Signal(
                    object: InputUseTests.microphone,
                    selector: kAudioDevicePropertyDeviceIsRunningSomewhere)
            }
        }

        var testDescription: String { rawValue }
    }

    static func watch(_ hal: FakeHAL) -> Watching {
        Watching(InputUse(ownPID: 1, hal: hal.hal, isRunning: { _ in false }))
    }

    // ADR 0003 D220
    @Test(arguments: Start.allCases)
    func anAppListedBeforeTheWatchIsHeardTakingTheMicrophoneLater(_ start: Start) async {
        let hal = FakeHAL([Self.ember(isRecording: false)], devices: [Self.microphone])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        #expect(await eventually { watching.reports == [AudioUse()] })
        hal.change(processes: [Self.ember(isRecording: true)], notifying: start.signal)
        #expect(
            await eventually {
                watching.reports == [AudioUse(), AudioUse(recording: [Self.emberApp])]
            })
    }

    // ADR 0003 D220
    @Test func anAppWhoseHelperIsListedAlreadyRecordingIsHeard() async {
        let hal = FakeHAL([Self.zoom])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        let first = AudioUse(recording: ["us.zoom.xos"], unheard: ["us.zoom.xos"])
        #expect(await eventually { watching.reports == [first] })
        hal.change(
            processes: [Self.zoom, Self.ember(isRecording: true)],
            notifying: HAL.Signal(
                object: HAL.system, selector: kAudioHardwarePropertyProcessObjectList))
        let both = AudioUse(recording: ["us.zoom.xos", Self.emberApp], unheard: ["us.zoom.xos"])
        #expect(await eventually { watching.reports == [first, both] })
    }

    enum Untied: String, CaseIterable, CustomTestStringConvertible {
        case anotherAppsProcess, microphoneAlreadyRunning, deviceList, processListItWasOnBefore

        var signal: HAL.Signal {
            switch self {
            case .anotherAppsProcess:
                HAL.Signal(
                    object: InputUseTests.zoom.object, selector: kAudioProcessPropertyIsRunning)
            case .microphoneAlreadyRunning: Start.microphoneRunsSomewhere.signal
            case .deviceList:
                HAL.Signal(object: HAL.system, selector: kAudioHardwarePropertyDevices)
            case .processListItWasOnBefore:
                HAL.Signal(object: HAL.system, selector: kAudioHardwarePropertyProcessObjectList)
            }
        }

        var testDescription: String { rawValue }
    }

    static let zoomFirst = AudioUse(recording: ["us.zoom.xos"], unheard: ["us.zoom.xos"])

    static func zoomThenEmber(
        after wait: Duration, notifying signal: HAL.Signal
    ) async -> [AudioUse] {
        let hal = FakeHAL([zoom, ember(isRecording: false)], devices: [microphone])
        let watching = watch(hal)
        defer { watching.stop() }
        guard await eventually({ watching.reports == [zoomFirst] }) else { return watching.reports }
        hal.change(
            processes: [zoom, ember(isRecording: true)], after: wait, notifying: signal)
        _ = await eventually { watching.reports.count == 2 }
        return watching.reports
    }

    // ADR 0003 D220
    @Test(arguments: Untied.allCases)
    func anAppFoundByASignalNotTiedToItsStartIsUnheard(_ untied: Untied) async {
        let found = AudioUse(
            recording: ["us.zoom.xos", Self.emberApp], unheard: ["us.zoom.xos", Self.emberApp])
        #expect(
            await Self.zoomThenEmber(after: .seconds(5), notifying: untied.signal) == [
                Self.zoomFirst, found,
            ])
    }

    // ADR 0003 D220
    @Test(arguments: [5, 250])
    func anAppFoundWithinTheTieOfAReadThatSawItOffIsHeardWhateverTheSignal(
        _ milliseconds: Int
    ) async {
        let joined = AudioUse(recording: ["us.zoom.xos", Self.emberApp], unheard: ["us.zoom.xos"])
        #expect(
            await Self.zoomThenEmber(
                after: .milliseconds(milliseconds),
                notifying: Untied.microphoneAlreadyRunning.signal) == [Self.zoomFirst, joined])
    }

    // ADR 0003 D220
    @Test func anAppFoundJustPastTheTieIsUnheard() async {
        let found = AudioUse(
            recording: ["us.zoom.xos", Self.emberApp], unheard: ["us.zoom.xos", Self.emberApp])
        #expect(
            await Self.zoomThenEmber(
                after: .milliseconds(251), notifying: Untied.microphoneAlreadyRunning.signal) == [
                    Self.zoomFirst, found,
                ])
    }

    // ADR 0003 D220
    @Test func anAppThatLeavesAndTakesTheMicrophoneAgainIsHeardTheSecondTime() async {
        let hal = FakeHAL([Self.ember(isRecording: true)])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        let first = AudioUse(recording: [Self.emberApp], unheard: [Self.emberApp])
        #expect(await eventually { watching.reports == [first] })
        hal.change(
            processes: [Self.ember(isRecording: false)], notifying: Start.processRunsInput.signal)
        #expect(await eventually { watching.reports == [first, AudioUse()] })
        hal.change(
            processes: [Self.ember(isRecording: true)], notifying: Start.processRunsInput.signal)
        #expect(
            await eventually {
                watching.reports == [first, AudioUse(), AudioUse(recording: [Self.emberApp])]
            })
    }

    // ADR 0003 D220
    @Test func anAppThatStartsPlayingIsReportedPlaying() async {
        let hal = FakeHAL([Self.ember(isRecording: false)])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        #expect(await eventually { watching.reports == [AudioUse()] })
        hal.change(
            processes: [Self.ember(isRecording: false, isPlaying: true)],
            notifying: HAL.Signal(
                object: Self.emberHelper, selector: kAudioProcessPropertyDevices,
                scope: kAudioObjectPropertyScopeOutput))
        #expect(
            await eventually {
                watching.reports == [AudioUse(), AudioUse(playing: [Self.emberApp])]
            })
    }

    @Test func aMicrophoneThatAppearsIsHeardWhenAnAppStartsIt() async {
        let hal = FakeHAL([Self.ember(isRecording: false)])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        #expect(await eventually { watching.reports == [AudioUse()] })
        hal.change(
            devices: [Self.microphone],
            notifying: HAL.Signal(object: HAL.system, selector: kAudioHardwarePropertyDevices))
        #expect(await eventually { hal.isListening(to: Start.microphoneRunsSomewhere.signal) })
        hal.change(
            processes: [Self.ember(isRecording: true)],
            notifying: Start.microphoneRunsSomewhere.signal)
        #expect(
            await eventually {
                watching.reports == [AudioUse(), AudioUse(recording: [Self.emberApp])]
            })
    }

    @Test func aWatchThatEndsLeavesNoListener() async {
        let hal = FakeHAL([Self.ember(isRecording: true)], devices: [Self.microphone])
        let watching = Self.watch(hal)
        let first = AudioUse(recording: [Self.emberApp], unheard: [Self.emberApp])
        #expect(await eventually { watching.reports == [first] })
        #expect(hal.listeners > 0)
        watching.stop()
        #expect(await eventually { hal.listeners == 0 && hal.ticking.isEmpty })
    }

    // ADR 0003 D221
    @Test func anAppTheHALNeverAnnouncesIsFoundWithinASecondAndHeardTakingTheMicrophone()
        async throws
    {
        let hal = FakeHAL([Self.zoom, Self.ember(isRecording: false)], devices: [Self.microphone])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        try #require(await eventually { watching.reports == [Self.zoomFirst] })
        try #require(hal.ticking == [.seconds(1)], "a running microphone is read every second")
        hal.change(processes: [Self.zoom, Self.ember(isRecording: true)])
        hal.tick()
        let found = AudioUse(recording: ["us.zoom.xos", Self.emberApp], unheard: ["us.zoom.xos"])
        #expect(await eventually { watching.reports == [Self.zoomFirst, found] })
        hal.change(
            processes: [Self.zoom, Self.ember(isRecording: true)],
            notifying: Start.processRunsInput.signal)
        hal.tick()
        for _ in 0..<20 { await Task.yield() }
        #expect(watching.reports == [Self.zoomFirst, found], "a late notice changes nothing")
    }

    // ADR 0003 D221
    @Test func nothingWakesTheWatchWhileNoMicrophoneRuns() async throws {
        let hal = FakeHAL([Self.ember(isRecording: false)], devices: [Self.microphone])
        let watching = Self.watch(hal)
        defer { watching.stop() }
        try #require(await eventually { watching.reports == [AudioUse()] })
        #expect(hal.ticking.isEmpty, "no microphone runs, so nothing wakes the watch")
        hal.change(
            processes: [Self.ember(isRecording: true)],
            notifying: Start.microphoneRunsSomewhere.signal)
        try #require(await eventually { watching.reports.count == 2 })
        #expect(hal.ticking == [.seconds(1)], "a microphone runs, so it is read every second")
        hal.change(
            processes: [Self.ember(isRecording: false)],
            notifying: Start.microphoneRunsSomewhere.signal)
        try #require(await eventually { watching.reports.count == 3 })
        #expect(hal.ticking.isEmpty, "the reads every second stop with the microphone")
    }

    // ADR 0003 D201
    @Test func aListenerTheHALRefusesIsAskedForAgainAtTheNextRead() async throws {
        let hal = FakeHAL([Self.ember(isRecording: false)], devices: [Self.microphone])
        hal.refuse(Start.processRunsIO.signal)
        let watching = Self.watch(hal)
        defer { watching.stop() }
        try #require(await eventually { watching.reports == [AudioUse()] })
        #expect(!hal.isListening(to: Start.processRunsIO.signal))
        hal.change(
            processes: [Self.ember(isRecording: true)],
            notifying: Start.processInputDevicesChange.signal)
        try #require(await eventually { watching.reports.count == 2 })
        #expect(hal.isListening(to: Start.processRunsIO.signal), "the next read asks again")
    }

    // ADR 0003 D221
    @Test func aReadOfThisMacsAudioTakesFarLessThanTheSecondBetweenReads() {
        let hal = HAL.live
        var took: [Duration] = []
        var objects = 0
        for _ in 0..<50 {
            let began = hal.uptime()
            let processes = hal.processes()
            let devices = hal.inputDevices()
            _ = InputUse.apps(of: processes, ownPID: getpid(), isRunning: { _ in false })
            took.append(hal.uptime() - began)
            objects = processes.count + devices.count
        }
        took.sort()
        let median = took[took.count / 2]
        print(
            "input use read: median \(median), slowest \(took.last ?? .zero), over \(took.count) reads of \(objects) audio processes and input devices"
        )
        #expect(median < .milliseconds(100))
    }

    @Test func theFakeReportsNowThenEachChangeAndForgetsAWatcherThatLeaves() async throws {
        let fake = FakeInputUse(["us.zoom.xos"])
        let reported = Mutex<[AudioUse]>([])
        let watching = Task {
            for await use in fake.changes() {
                let count = reported.withLock { reports in
                    reports.append(use)
                    return reports.count
                }
                if count == 2 { break }
            }
        }
        defer { watching.cancel() }
        try #require(await eventually { reported.withLock { $0.count == 1 } })
        fake.post([], playing: ["us.zoom.xos"])
        try #require(await eventually { reported.withLock { $0.count == 2 } })
        await watching.value
        #expect(
            reported.withLock { $0 } == [
                AudioUse(recording: ["us.zoom.xos"], unheard: ["us.zoom.xos"]),
                AudioUse(playing: ["us.zoom.xos"]),
            ])
        #expect(fake.watchers == 0)
    }

    @Test func aFakeTracksBuffersCutLikeARealOne() async throws {
        let track = FakeTrack()
        let stream = try await track.start()
        await #expect(throws: CaptureError.alreadyRunning) { try await track.start() }
        var audio = Track()
        audio.silence(0.5)
        audio.tone(1.5)
        audio.silence(1)
        for (_, buffer) in audio.buffers { track.deliver(buffer) }
        await track.stop()
        var cutter = PhraseCutter()
        var phrases = Phrases()
        for await buffer in stream { phrases.take(cutter.add(buffer), at: 0) }
        phrases.take(cutter.finish(), at: 0)
        #expect(phrases.made.count == 1)
        #expect(track.starts == 1 && track.stops == 1 && !track.isRunning)
    }
}
