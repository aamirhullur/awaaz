import AppKit
import AwaazCore
import AwaazMeetings
import AwaazTestSupport
import Testing

@testable import Awaaz

// ADR 0017 D36
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CallWatcherTests {
    static let zoom = CallWatch.Call(bundleID: "us.zoom.xos", appName: "zoom.us", service: .zoom)
    static let meet = CallWatch.Call(
        bundleID: "com.google.Chrome", appName: "Google Chrome", service: .meet)

    final class Tabs {
        var sites: [pid_t: String] = [:]
        var reads = 0
    }

    final class Rig {
        let microphone = FakeInputUse()
        let clock = TestClock()
        let tabs = Tabs()
        let watcher: CallWatcher
        var started: [CallWatch.Call] = []
        var sites: [pid_t: String] {
            get { tabs.sites }
            set { tabs.sites = newValue }
        }
        var reads: Int { tabs.reads }

        init(rules: [String: CallRule] = [:], starts: Bool = true) {
            var parts = CallWatcher.Parts.quiet
            parts.inputUse = microphone
            parts.clock = clock
            parts.open = {
                [
                    CallApp.OpenApp(pid: 10, bundleID: "us.zoom.xos", policy: .regular),
                    CallApp.OpenApp(pid: 20, bundleID: "com.google.Chrome", policy: .regular),
                ]
            }
            parts.name = { $0.pid == 10 ? "zoom.us" : "Google Chrome" }
            parts.isBrowser = { id, _ in id == "com.google.Chrome" }
            parts.site = { [tabs] pid in
                tabs.reads += 1
                return tabs.sites[pid]
            }
            watcher = CallWatcher(ownBundleID: "com.example.awaaz", parts: parts)
            watcher.rules = { rules }
            watcher.starts = { [unowned self] call in
                started.append(call)
                return starts
            }
        }

        func follow() -> Self {
            watcher.follow()
            return self
        }
    }

    @Test func aCallAppOnTheMicrophoneIsAskedAboutAndOfferedByItsService() async {
        let rig = Rig().follow()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        #expect(
            rig.watcher.calls.map(CallApp.init).map(MeetingMenu.recordTitle) == ["Record Zoom Call"]
        )
    }

    @Test func alwaysStartsTheMeetingWithoutAsking() async {
        let rig = Rig(rules: ["us.zoom.xos": .always]).follow()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.started == [Self.zoom] })
        #expect(rig.watcher.asking == nil)
    }

    @Test func aBrowserIsAskedAboutOnlyWhenItsTabIsACall() async {
        let quiet = Rig()
        quiet.sites[20] = "docs.example.com"
        _ = quiet.follow()
        quiet.microphone.post(["com.google.Chrome"])
        #expect(await eventually { quiet.reads == 1 && quiet.watcher.calls.count == 1 })
        #expect(quiet.watcher.asking == nil)
        let meeting = Rig()
        meeting.sites[20] = "meet.google.com"
        _ = meeting.follow()
        meeting.microphone.post(["com.google.Chrome"])
        #expect(await eventually { meeting.watcher.asking == Self.meet })
    }

    @Test func theAskGoesOnlyOnceTheCallHasBeenOffTheMicrophoneForTheGrace() async {
        let rig = Rig().follow()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.microphone.post([])
        #expect(await eventually { rig.clock.sleeping == 1 })
        await rig.clock.advance(by: MeetingCoordinator.endGrace - .seconds(1))
        #expect(rig.watcher.asking == Self.zoom)
        await rig.clock.advance(by: .seconds(1))
        #expect(await eventually { rig.watcher.asking == nil })
    }

    @Test func aCallBackInsideTheGraceIsNotAskedAboutAgain() async {
        let rig = Rig().follow()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.watcher.answered(Self.zoom)
        rig.microphone.post([])
        #expect(await eventually { rig.clock.sleeping == 1 })
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.clock.sleeping == 0 })
        await rig.clock.advance(by: MeetingCoordinator.endGrace)
        #expect(rig.watcher.asking == nil)
    }

    @Test func aStartThatFailsLetsTheNextCallStart() async {
        let rig = Rig(rules: ["us.zoom.xos": .always, "meet": .always], starts: false)
        rig.sites[20] = "meet.google.com"
        _ = rig.follow()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await eventually { rig.started == [Self.zoom] })
        rig.microphone.post(["us.zoom.xos", "com.google.Chrome"])
        #expect(await eventually { rig.started == [Self.zoom, Self.meet] })
    }
}
