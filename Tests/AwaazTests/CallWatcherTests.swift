import AppKit
import AwaazCore
import AwaazMeetings
import AwaazStore
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazAudio

// ADR 0017 D39
@MainActor
@Suite struct CallWatcherTests {
    static let ember = "com.example.ember"
    static let own = ProcessInfo.processInfo.processIdentifier
    static let zoom = CallWatch.Call(bundleID: "us.zoom.xos", appName: "zoom.us", service: .zoom)
    static let meet = CallWatch.Call(bundleID: ember, appName: "Ember", service: .meet)
    static let emberCall = CallWatch.Call(bundleID: ember, appName: "Ember", service: nil)
    static let parley = "com.example.parley"
    static let parleyCall = CallWatch.Call(bundleID: parley, appName: "Parley", service: nil)

    // ADR 0017 D34
    static func holds(_ clock: TestClock) async -> Bool {
        let held = clock.now.advanced(by: CallWatcher.hold)
        guard await eventually({ clock.deadlines.contains(held) }) else { return false }
        await clock.advance(by: CallWatcher.hold)
        return true
    }

    final class Tabs {
        var sites: [pid_t: String] = [:]
        var reads = 0
        var probes = 0
        var holding = false
        var held: [CheckedContinuation<Void, Never>] = []

        func read(_ pid: pid_t) async -> String? {
            reads += 1
            if holding { await withCheckedContinuation { held.append($0) } }
            return sites[pid]
        }

        func release() {
            holding = false
            for read in held { read.resume() }
            held = []
        }

        var holdsProbes = false
        var probesHeld: [CheckedContinuation<Void, Never>] = []

        func probe(_ id: String) async -> Bool {
            probes += 1
            if holdsProbes { await withCheckedContinuation { probesHeld.append($0) } }
            return id == CallWatcherTests.ember
        }

        func releaseProbes() {
            holdsProbes = false
            for probe in probesHeld { probe.resume() }
            probesHeld = []
        }
    }

    // ADR 0003 D221
    nonisolated final class TickingHAL: Sendable {
        private struct State {
            var processes: [AudioProcess]
            var now: Duration = .zero
            var tick: (queue: DispatchQueue, action: HAL.Action)?
        }

        static let microphone: AudioObjectID = 0x7FFF_0030
        private let state: Mutex<State>

        init(_ processes: [AudioProcess]) {
            state = Mutex(State(processes: processes))
        }

        var hal: HAL {
            HAL(
                processes: { self.state.withLock { $0.processes } },
                inputDevices: { [HAL.Device(object: Self.microphone, isRunning: true)] },
                uptime: { self.state.withLock { $0.now } },
                listen: { _, _, _ in 0 },
                unlisten: { _, _, _ in },
                every: { _, queue, action in
                    self.state.withLock { $0.tick = (queue, action) }
                    return { self.state.withLock { $0.tick = nil } }
                })
        }

        var isTicking: Bool { state.withLock { $0.tick != nil } }

        func silently(_ processes: [AudioProcess]) {
            state.withLock { $0.processes = processes }
        }

        func tick() {
            let tick = state.withLock { state in
                state.now += .seconds(1)
                return state.tick
            }
            guard let tick else { return }
            tick.queue.async { tick.action() }
        }

        static func process(
            _ object: AudioObjectID, pid: pid_t, app: String, isRecording: Bool
        ) -> AudioProcess {
            AudioProcess(
                object: object, pid: pid, bundleID: app + ".helper", app: app, isPlaying: false,
                isRecording: isRecording)
        }
    }

    final class Rig {
        let microphone: FakeInputUse
        let clock = TestClock()
        let tabs = Tabs()
        let workspace = NotificationCenter()
        let watcher: CallWatcher
        var started: [CallWatch.Call] = []
        var rules: [String: CallRule]
        var ready = true
        var startsHold = false
        var startsHeld: [CheckedContinuation<Void, Never>] = []

        init(
            rules: [String: CallRule] = [:], onMicrophone: Set<String> = [], site: String? = nil,
            calendar: any MeetingCalendar = NoCalendar(), inputUse: (any InputUseWatching)? = nil
        ) {
            self.rules = rules
            microphone = FakeInputUse(onMicrophone)
            tabs.sites[CallWatcherTests.own] = site
            var parts = CallWatcher.Parts.quiet
            parts.inputUse = inputUse ?? microphone
            parts.clock = clock
            parts.workspace = workspace
            parts.calendar = calendar
            parts.open = {
                [
                    CallApp.OpenApp(pid: 10, bundleID: "us.zoom.xos", policy: .regular),
                    CallApp.OpenApp(pid: 11, bundleID: parley, policy: .regular),
                    CallApp.OpenApp(pid: CallWatcherTests.own, bundleID: ember, policy: .regular),
                    CallApp.OpenApp(pid: 12, bundleID: "com.apple.VoiceMemos", policy: .regular),
                ]
            }
            parts.name = { [10: "zoom.us", 11: "Parley", 12: "Voice Memos"][$0.pid] ?? "Ember" }
            parts.isBrowser = { [tabs] id, _ in await tabs.probe(id) }
            parts.site = { [tabs] pid in await tabs.read(pid) }
            watcher = CallWatcher(ownBundleID: "com.example.awaaz", parts: parts)
            watcher.rules = { [unowned self] in self.rules }
            watcher.canStart = { [unowned self] in ready }
            watcher.starts = { [unowned self] call in
                started.append(call)
                if startsHold { await withCheckedContinuation { startsHeld.append($0) } }
                return true
            }
            watcher.follow()
        }

        var site: String? {
            get { tabs.sites[CallWatcherTests.own] }
            set { tabs.sites[CallWatcherTests.own] = newValue }
        }

        func holdsTheMicrophone() async -> Bool {
            await CallWatcherTests.holds(clock)
        }

        func releaseStarts() {
            startsHold = false
            for start in startsHeld { start.resume() }
            startsHeld = []
        }

        func switchTab(to site: String) {
            self.site = site
            workspace.post(
                name: NSWorkspace.didActivateApplicationNotification, object: nil,
                userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
        }

        func callOn(_ site: String) async -> Bool {
            self.site = site
            microphone.post([ember])
            let named = await eventually {
                self.watcher.calls.contains { $0.bundleID == ember && $0.service != nil }
            }
            guard named, await holdsTheMicrophone() else { return false }
            return await eventually { self.watcher.asking?.bundleID == ember }
        }
    }

    @Test func aCallAppOnTheMicrophoneIsAskedAboutAndOfferedByItsService() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        #expect(
            rig.watcher.calls.map(CallApp.init).map(MeetingMenu.recordTitle) == ["Record Zoom Call"]
        )
    }

    // ADR 0017 D34
    @Test func anAppOffTheTableThatHoldsTheMicrophoneTwoSecondsIsAskedAbout() async throws {
        let rig = Rig()
        rig.microphone.post([Self.parley])
        #expect(await eventually { rig.watcher.calls == [Self.parleyCall] })
        #expect(rig.watcher.asking == nil, "not before it has held the microphone for 2 s")
        try #require(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.parleyCall })
        #expect(
            rig.watcher.calls.map(CallApp.init).map(MeetingMenu.recordTitle) == [
                "Record Parley Call"
            ])
    }

    // ADR 0017 D34
    @Test func aCallAppThatLetsGoOfTheMicrophoneWithinTwoSecondsIsNotAskedAbout() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls == [Self.zoom] })
        #expect(rig.watcher.asking == nil, "a call app too is asked about only after 2 s")
        rig.microphone.post([])
        #expect(await eventually { rig.watcher.calls.isEmpty })
        await rig.clock.advance(by: CallWatcher.hold)
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.asking == nil)
    }

    // ADR 0017 D34
    @Test func aCallAppThatLetsGoAndComesBackIsAskedTwoSecondsAfterItCameBack() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        let first = rig.clock.now.advanced(by: CallWatcher.hold)
        #expect(await eventually { rig.clock.deadlines.contains(first) })
        await rig.clock.advance(by: .milliseconds(1500))
        rig.microphone.post([])
        #expect(await eventually { rig.watcher.calls.isEmpty })
        await rig.clock.advance(by: .milliseconds(400))
        rig.microphone.post(["us.zoom.xos"])
        let second = rig.clock.now.advanced(by: CallWatcher.hold)
        #expect(await eventually { rig.clock.deadlines == [second] })
        await rig.clock.advance(by: .milliseconds(100))
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.asking == nil, "not at 2 s, from the first take")
        await rig.clock.advance(by: .milliseconds(1800))
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.asking == nil, "not at 3.8 s")
        await rig.clock.advance(by: .milliseconds(100))
        #expect(await eventually { rig.watcher.asking == Self.zoom }, "at 3.9 s")
    }

    // ADR 0017 D34
    @Test func aCallSteadyWhileAnotherIsAskedAboutIsAskedWhenThatAskCloses() async throws {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { rig.watcher.asking == Self.zoom })
        rig.microphone.post(["us.zoom.xos", Self.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.asking == Self.zoom)
        rig.watcher.answered(Self.zoom)
        #expect(rig.watcher.asking == Self.parleyCall)
    }

    // ADR 0017 D35
    @Test func aBrowserCallWithNoServiceIsAskedAboutUnderAlwaysAndOffersNoAlways() async throws {
        let rig = Rig(rules: [Self.ember: .always])
        rig.site = "docs.example.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.tabs.reads == 1 && rig.watcher.calls == [Self.emberCall] })
        try #require(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
        #expect(rig.started.isEmpty)
        #expect(!rig.watcher.takesAlways(Self.emberCall))
        let meet = Rig()
        #expect(await meet.callOn("meet.google.com"))
        #expect(meet.watcher.takesAlways(Self.meet))
    }

    // ADR 0017 D54
    @Test func theCalendarIsReadOnlyForACallNeverForARecorderOrAnAppNotOpen() async throws {
        let calendar = FakeCalendar(access: .granted)
        let rig = Rig(calendar: calendar)
        rig.microphone.post(["com.apple.VoiceMemos", "com.example.ghost"])
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.checked == 0)
        rig.microphone.post(["com.apple.VoiceMemos", "com.example.ghost", "us.zoom.xos"])
        #expect(await eventually { calendar.checked == 1 })
        try #require(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        #expect(calendar.checked == 1)
    }

    // ADR 0017 D54
    @Test func theCalendarIsNotReadWhileAMeetingRecords() async throws {
        let calendar = FakeCalendar(access: .granted)
        let rig = Rig(calendar: calendar)
        rig.watcher.meetingRuns = { true }
        rig.watcher.meeting(isRunning: true)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls == [Self.zoom] })
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.checked == 0)
        #expect(rig.watcher.asking == nil)
        rig.watcher.meetingRuns = { false }
        rig.watcher.meeting(isRunning: false)
        rig.microphone.post([Self.parley, "us.zoom.xos"])
        #expect(await eventually { calendar.checked == 1 })
    }

    // ADR 0017 D54
    @Test func theCalendarIsNotReadWhileTheWatchersOwnStartIsHeldOrUnderWay() async throws {
        let calendar = FakeCalendar(access: .granted)
        let rig = Rig(rules: ["meet": .always], calendar: calendar)
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        try #require(await eventually { rig.watcher.calls == [Self.meet] })
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { calendar.checked == 1 })
        rig.microphone.post([Self.ember, Self.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.checked == 1, "not while its start is held")
        rig.startsHold = true
        rig.ready = true
        rig.watcher.startsAllowed()
        try #require(await eventually { rig.started == [Self.meet] })
        rig.microphone.post([Self.ember, Self.parley, "us.zoom.xos"])
        try #require(await eventually { rig.watcher.calls.count == 3 })
        for _ in 0..<20 { await Task.yield() }
        #expect(calendar.checked == 1, "not while its start is under way")
        rig.releaseStarts()
    }

    // ADR 0017 D54
    @Test func aCalendarReadStillOutWhenARecordingStartsIsDropped() async throws {
        let calendar = FakeCalendar(access: .granted)
        calendar.hold()
        let rig = Rig(calendar: calendar)
        rig.microphone.post(["us.zoom.xos"])
        try #require(await eventually { calendar.waiting == 1 })
        rig.watcher.meetingRuns = { true }
        rig.watcher.meeting(isRunning: true)
        calendar.release()
        try #require(await eventually { calendar.answered == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.schedules["us.zoom.xos"] == nil)
    }

    // ADR 0017 D34
    @Test func aCallWaitingThatLetsGoOfTheMicrophoneForAMomentIsAskedOnceItHoldsItAgain()
        async throws
    {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { rig.watcher.asking == Self.zoom })
        rig.microphone.post(["us.zoom.xos", Self.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        try #require(await rig.holdsTheMicrophone())
        rig.microphone.post(["us.zoom.xos"])
        try #require(await eventually { rig.watcher.calls == [Self.zoom] })
        await rig.clock.advance(by: .milliseconds(300))
        rig.microphone.post(["us.zoom.xos", Self.parley])
        let held = rig.clock.now.advanced(by: CallWatcher.hold)
        try #require(await eventually { rig.clock.deadlines.contains(held) })
        await rig.clock.advance(by: .seconds(1))
        rig.watcher.answered(Self.zoom)
        #expect(rig.watcher.asking == nil, "not before it has held the microphone again")
        await rig.clock.advance(by: .seconds(1))
        #expect(await eventually { rig.watcher.asking == Self.parleyCall })
    }

    // ADR 0017 D34
    @Test func aCallHeldTwoSecondsDuringAHeldStartIsAskedWhenThatStartIsDropped() async throws {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        try #require(await eventually { rig.watcher.calls == [Self.meet] })
        try #require(await rig.holdsTheMicrophone())
        rig.microphone.post([Self.ember, Self.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        try #require(await rig.holdsTheMicrophone())
        rig.microphone.post([Self.parley])
        try #require(await eventually { rig.clock.sleeping == 1 })
        await rig.clock.advance(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.watcher.asking == Self.parleyCall })
        #expect(rig.started.isEmpty)
    }

    // ADR 0017 D35
    @Test func aBrowserWhoseCheckLandsAfterItsHoldIsNeverStartedAsAPlainApp() async throws {
        let rig = Rig(rules: [Self.ember: .always])
        rig.site = "docs.example.com"
        rig.tabs.holdsProbes = true
        rig.microphone.post([Self.ember])
        try #require(await eventually { rig.tabs.probesHeld.count == 1 })
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.started.isEmpty)
        #expect(rig.watcher.asking == nil, "not before its browser check lands")
        rig.tabs.releaseProbes()
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
        #expect(rig.started.isEmpty)
    }

    // ADR 0003 D221
    @Test func aMeetTakeOnlyTheSecondsReadFindsIsNamedGoogleMeetFromItsTab() async throws {
        let zoom = TickingHAL.process(0x7FFF_0013, pid: 130, app: "us.zoom.xos", isRecording: true)
        let ember = { TickingHAL.process(0x7FFF_0020, pid: 200, app: Self.ember, isRecording: $0) }
        let mac = TickingHAL([zoom, ember(false)])
        let rig = Rig(
            site: "meet.google.com",
            inputUse: InputUse(ownPID: 1, hal: mac.hal, isRunning: { _ in false }))
        try #require(await eventually { rig.watcher.calls == [Self.zoom] && mac.isTicking })
        mac.silently([zoom, ember(true)])
        mac.tick()
        #expect(await eventually { rig.watcher.calls.contains(Self.meet) })
        #expect(rig.tabs.reads == 1)
    }

    @Test func alwaysStartsTheMeetingWithoutAsking() async {
        let rig = Rig(rules: ["meet": .always])
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.started == [Self.meet] })
        #expect(rig.watcher.asking == nil)
    }

    // ADR 0017 D34
    @Test func aBrowserOnAPageThatIsNoCallIsAskedAboutUnderItsOwnName() async {
        let rig = Rig()
        rig.site = "docs.example.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.tabs.reads == 1 && rig.watcher.calls == [Self.emberCall] })
        #expect(rig.watcher.asking == nil)
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
        #expect(await Rig().callOn("meet.google.com"))
    }

    @Test func aBrowserTabIsReadOnceForManyMicrophoneEvents() async {
        let rig = Rig()
        rig.site = "docs.example.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.tabs.reads == 1 })
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        rig.microphone.post([Self.ember])
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls.count == 1 })
        #expect(rig.tabs.reads == 1)
    }

    @Test func aCallSiteInFrontAfterTheBrowserTookTheMicrophoneDoesNotNameTheCall() async {
        let rig = Rig()
        rig.site = "call.example.org"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.tabs.reads == 1 && rig.watcher.calls == [Self.emberCall] })
        #expect(await rig.holdsTheMicrophone())
        rig.switchTab(to: "app.slack.com")
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(rig.watcher.calls.filter { $0.bundleID == Self.ember } == [Self.emberCall])
        #expect(rig.tabs.reads == 1)
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
    }

    // ADR 0017 D48
    @Test func aBrowserOnTheMicrophoneBeforeTheWatchStartsIsNotNamedByItsFrontTab() async {
        let rig = Rig(onMicrophone: [Self.ember], site: "app.slack.com")
        #expect(await eventually { rig.tabs.probes == 1 })
        #expect(await rig.holdsTheMicrophone())
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(rig.watcher.calls.filter { $0.bundleID == Self.ember } == [Self.emberCall])
        #expect(rig.tabs.reads == 0)
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
    }

    // ADR 0017 D48
    @Test func aBrowserTheWatchDidNotHearTakeTheMicrophoneIsNotNamedOrStarted() async {
        let rig = Rig(rules: ["meet": .always])
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember], unheard: [Self.ember])
        #expect(await eventually { rig.tabs.probes == 1 })
        #expect(await rig.holdsTheMicrophone())
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(rig.watcher.calls.filter { $0.bundleID == Self.ember } == [Self.emberCall])
        #expect(rig.tabs.reads == 0)
        #expect(rig.started.isEmpty)
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
    }

    @Test func theAskGoesOnlyOnceTheCallHasBeenOffTheMicrophoneForTheGrace() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.microphone.post([])
        #expect(await eventually { rig.clock.sleeping == 1 })
        await rig.clock.advance(by: MeetingCoordinator.endGrace - .seconds(1))
        #expect(rig.watcher.asking == Self.zoom)
        await rig.clock.advance(by: .seconds(1))
        #expect(await eventually { rig.watcher.asking == nil })
    }

    @Test func aBrowserThatLeavesTheMicrophoneDuringItsTabReadDoesNotStartAlways() async {
        let rig = Rig(rules: ["meet": .always])
        rig.site = "meet.google.com"
        rig.tabs.holding = true
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.tabs.held.count == 1 })
        rig.microphone.post([])
        #expect(await eventually { rig.watcher.calls.isEmpty })
        rig.tabs.release()
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.started.isEmpty)
        #expect(rig.watcher.calls.isEmpty)
    }

    // ADR 0017 D49
    @Test func aPlainBrowserCallTakenBackInsideTheGraceIsNotNamedByTheTabInFront() async {
        let rig = Rig(onMicrophone: [Self.ember], site: "meet.google.com")
        #expect(await eventually { rig.tabs.probes == 1 })
        rig.site = "app.slack.com"
        rig.microphone.post([])
        #expect(await eventually { rig.watcher.calls.isEmpty })
        rig.microphone.post([Self.ember])
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(rig.watcher.calls.filter { $0.bundleID == Self.ember } == [Self.emberCall])
        #expect(rig.tabs.reads == 0)
    }

    // ADR 0017 D49
    @Test func aPlainBrowserCallWhoseQuickRetakeMayBeOneReportIsNotNamedByTheTabInFront() async {
        let rig = Rig(onMicrophone: [Self.ember], site: "meet.google.com")
        #expect(await eventually { rig.tabs.probes == 1 })
        rig.site = "app.slack.com"
        rig.microphone.post([])
        rig.microphone.post([Self.ember])
        rig.microphone.post([Self.ember, "us.zoom.xos"])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(rig.watcher.calls.filter { $0.bundleID == Self.ember } == [Self.emberCall])
        #expect(rig.tabs.reads == 0)
    }

    // ADR 0017 D49
    @Test func aPlainBrowserCallTakenBackAfterTheGraceIsReadAsANewCall() async {
        let rig = Rig(onMicrophone: [Self.ember], site: "app.slack.com")
        #expect(await eventually { rig.tabs.probes == 1 })
        rig.microphone.post([])
        let forget = rig.clock.now.advanced(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.watcher.calls.isEmpty })
        #expect(await eventually { rig.clock.deadlines.contains(forget) })
        await rig.clock.advance(by: MeetingCoordinator.endGrace)
        rig.microphone.post([Self.ember])
        let slack = CallWatch.Call(bundleID: Self.ember, appName: "Ember", service: .slackHuddle)
        #expect(await eventually { rig.tabs.reads == 1 && rig.watcher.calls == [slack] })
    }

    // ADR 0017 D49
    @Test func aRetakeInsideTheGraceKeepsTheCallsServiceAndAfterTheGraceIsANewCall() async {
        let rig = Rig(rules: ["zoom": .always])
        #expect(await rig.callOn("meet.google.com"))
        rig.watcher.answered(Self.meet)
        rig.microphone.post([])
        let grace = rig.clock.now.advanced(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.clock.deadlines == [grace] })
        rig.site = "app.zoom.us"
        rig.microphone.post([Self.ember])
        #expect(await eventually { !rig.clock.deadlines.contains(grace) })
        #expect(rig.watcher.calls == [Self.meet])
        #expect(rig.tabs.reads == 1)
        #expect(rig.started.isEmpty)
        #expect(rig.watcher.asking == nil)
        rig.microphone.post([])
        let again = rig.clock.now.advanced(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.clock.deadlines.contains(again) })
        await rig.clock.advance(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.watcher.calls.isEmpty })
        rig.microphone.post([Self.ember])
        #expect(await rig.holdsTheMicrophone())
        let zoomTab = CallWatch.Call(bundleID: Self.ember, appName: "Ember", service: .zoom)
        #expect(await eventually { rig.started == [zoomTab] })
        #expect(rig.tabs.reads == 2)
    }

    @Test func anAppThatQuitsEndsItsCallAtOnce() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.watcher.quit("us.zoom.xos")
        #expect(rig.watcher.asking == nil)
        #expect(rig.watcher.calls.isEmpty)
        #expect(rig.clock.sleeping == 0)
    }

    @Test func anAlwaysStartWaitsForTheStore() async {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.started.isEmpty)
        rig.ready = true
        rig.watcher.startsAllowed()
        #expect(await eventually { rig.started == [Self.meet] })
    }

    @Test func aHeldStartWhoseCallEndedNeverStartsAndTheNextCallIsAsked() async {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        rig.microphone.post([])
        #expect(await eventually { rig.clock.sleeping == 1 })
        await rig.clock.advance(by: MeetingCoordinator.endGrace)
        #expect(await eventually { rig.clock.sleeping == 0 })
        rig.ready = true
        rig.watcher.startsAllowed()
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.started.isEmpty)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
    }

    @Test func aHeldStartInItsGraceStartsWhenTheStoreOpens() async {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        rig.microphone.post([])
        #expect(await eventually { rig.clock.sleeping == 1 })
        rig.ready = true
        rig.watcher.startsAllowed()
        #expect(await eventually { rig.started == [Self.meet] })
    }

    @Test func aHeldStartWhoseRuleIsNoLongerAlwaysNeverStarts() async {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        rig.rules = ["meet": .never]
        rig.watcher.rulesChanged()
        rig.ready = true
        rig.watcher.startsAllowed()
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.started.isEmpty)
        #expect(rig.watcher.asking == nil)
    }

    // ADR 0017 D39
    @Test func aHeldStartWhoseRuleIsNowAskIsAskedAboutWhileItHoldsTheMicrophone() async {
        let rig = Rig(rules: ["meet": .always])
        rig.ready = false
        rig.site = "meet.google.com"
        rig.microphone.post([Self.ember])
        #expect(await eventually { rig.watcher.calls == [Self.meet] })
        #expect(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        rig.rules = ["meet": .ask]
        rig.watcher.rulesChanged()
        rig.ready = true
        rig.watcher.startsAllowed()
        #expect(await eventually { rig.watcher.asking == Self.meet })
        #expect(rig.started.isEmpty)
    }

    @Test func aRuleSetToNeverTakesTheAskBackAtOnce() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.rules = ["us.zoom.xos": .never]
        rig.watcher.rulesChanged()
        #expect(rig.watcher.asking == nil)
    }

    @Test func anAppThatQuitsIsNotAskedAboutAgainWhileTheMicrophoneLags() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.watcher.quit("us.zoom.xos")
        rig.microphone.post(["us.zoom.xos", Self.ember])
        #expect(await eventually { rig.tabs.reads == 1 })
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.emberCall })
        #expect(rig.watcher.calls.map(\.bundleID) == [Self.ember])
        rig.watcher.answered(Self.emberCall)
        rig.microphone.post([])
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom }, "a relaunch is a new call")
    }

    @Test func anAppRelaunchedWhileTheMicrophoneLagsIsAskedAboutAgain() async {
        let rig = Rig()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.watcher.quit("us.zoom.xos")
        #expect(rig.watcher.asking == nil)
        rig.watcher.launched("us.zoom.xos")
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
    }

    @Test func droppingTheWatcherRemovesItsMicrophoneListener() async {
        let microphone = FakeInputUse()
        var parts = CallWatcher.Parts.quiet
        parts.inputUse = microphone
        var watcher: CallWatcher? = CallWatcher(ownBundleID: "com.example.awaaz", parts: parts)
        watcher?.follow()
        #expect(await eventually { microphone.watchers == 1 })
        watcher = nil
        #expect(await eventually { microphone.watchers == 0 })
    }

    @Test func droppingTheAppRemovesItsMicrophoneListener() async throws {
        let microphone = FakeInputUse()
        var parts = CallWatcher.Parts.quiet
        parts.inputUse = microphone
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "cw-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = TestDefaults()
        let leftovers: Leftovers
        do {
            let app = AppState(
                offscreen: nil, defaults: defaults, storeDirectory: folder, callParts: parts)
            leftovers = Leftovers(app, app.coordinator)
            #expect(await eventually { microphone.watchers == 1 })
            #expect(app.isOffscreen)
        }
        #expect(await eventually { microphone.watchers == 0 })
        // ADR 0013 D434
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    final class Gate: TrackCapturing {
        let track = FakeTrack()
        private let opened = Mutex<CheckedContinuation<Void, Never>?>(nil)
        private let waiting = Mutex(false)
        private let isOpen: Bool

        init(isOpen: Bool = false) {
            self.isOpen = isOpen
        }

        var isWaiting: Bool { waiting.withLock { $0 } }

        func start() async throws -> AsyncStream<CapturedBuffer> {
            if !isOpen {
                await withCheckedContinuation { continuation in
                    opened.withLock { $0 = continuation }
                    waiting.withLock { $0 = true }
                }
            }
            return try await track.start()
        }

        func stop() async { await track.stop() }

        func open() { opened.withLock { $0 }?.resume() }
    }

    final class App {
        let microphone = FakeInputUse()
        let clock = TestClock()
        let folder = URL(filePath: NSTemporaryDirectory()).appending(
            path: "cw-\(UUID().uuidString.prefix(8))")
        let call: Gate
        let defaults = TestDefaults()
        let store: TakeStore
        let state: AppState
        let leftovers: Leftovers

        init(callStarts: Bool = false, browsers: Set<String> = []) throws {
            call = Gate(isOpen: callStarts)
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            self.store = store
            var callParts = CallWatcher.Parts.quiet
            callParts.inputUse = microphone
            callParts.clock = clock
            callParts.open = {
                [
                    CallApp.OpenApp(pid: 10, bundleID: "us.zoom.xos", policy: .regular),
                    CallApp.OpenApp(pid: 11, bundleID: "com.example.parley", policy: .regular),
                ]
            }
            callParts.name = { $0.pid == 10 ? "zoom.us" : "Parley" }
            callParts.isBrowser = { id, _ in browsers.contains(id) }
            var meetingParts = MeetingCoordinator.Parts()
            meetingParts.callTrack = { [call] _ in call }
            meetingParts.youTrack = { _ in FakeTrack() }
            meetingParts.inputUse = FakeInputUse()
            meetingParts.route = { .headphones }
            meetingParts.process = { _ in nil }
            // ADR 0017 D46
            meetingParts.systemAudio = { true }
            let state = AppState(
                offscreen: store, defaults: defaults,
                storeDirectory: folder.appending(path: "store"), meetingParts: meetingParts,
                callParts: callParts)
            self.state = state
            leftovers = Leftovers(state, state.coordinator, store)
        }

        // ADR 0013 D434
        static func run(_ body: (App) async throws -> Void) async throws {
            let leftovers: Leftovers
            do {
                let app = try App()
                defer { app.clock.stop() }
                leftovers = app.leftovers
                try await body(app)
            }
            #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
        }

        func holdsTheMicrophone() async -> Bool {
            await CallWatcherTests.holds(clock)
        }

        isolated deinit {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test func aMeetingStillStartingHoldsTheAskBack() async throws {
        try await App.run { app in
            await app.state.meetings.open(app.store)
            let starting = Task {
                await app.state.record(CallApp(bundleID: "com.example.parley", name: "Parley"))
            }
            #expect(await eventually { app.call.isWaiting })
            app.microphone.post(["us.zoom.xos"])
            #expect(await eventually { app.state.callWatcher.calls == [Self.zoom] })
            #expect(await app.holdsTheMicrophone())
            for _ in 0..<20 { await Task.yield() }
            #expect(app.state.callWatcher.asking == nil)
            app.call.open()
            await starting.value
            await app.state.stopRecording()
        }
    }

    @Test func aRuleSetToNeverInSettingsTakesTheAskBack() async throws {
        try await App.run { app in
            app.microphone.post(["us.zoom.xos"])
            #expect(await app.holdsTheMicrophone())
            #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
            app.state.settings.callRules["us.zoom.xos"] = .never
            #expect(await eventually { app.state.callWatcher.asking == nil })
        }
    }
}
