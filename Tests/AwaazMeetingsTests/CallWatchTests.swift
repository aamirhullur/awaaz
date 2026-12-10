import AwaazCore
import Testing

@testable import AwaazMeetings

// ADR 0017 D34
@Suite struct CallWatchTests {
    typealias User = CallWatch.MicUser

    private let own = "com.example.awaaz"
    private let zoom = User(bundleID: "us.zoom.xos", name: "zoom.us", isSteady: true)
    private let slack = User(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", isSteady: true)
    private let parley = User(bundleID: "com.example.parley", name: "Parley", isSteady: true)
    private let chrome = User(
        bundleID: "com.google.Chrome", name: "Google Chrome", isBrowser: true, isSteady: true)
    private let chromeOnMeet = User(
        bundleID: "com.google.Chrome", name: "Google Chrome", isBrowser: true, tab: .meet,
        isSteady: true)

    private func call(_ user: User, _ service: CallApps.Service?) -> CallWatch.Call {
        CallWatch.Call(bundleID: user.bundleID, appName: user.name, service: service)
    }

    @Test func aCallAppTakingTheMicrophoneIsAskedAboutOnce() {
        var watch = CallWatch(ownBundleID: own)
        #expect(watch.micUsers([zoom], rules: [:]) == [.ask(call(zoom, .zoom))])
        #expect(watch.micUsers([zoom], rules: [:]) == [])
        #expect(watch.micUsers([zoom, parley], rules: [:]) == [])
        #expect(watch.asking == call(zoom, .zoom))
    }

    @Test func alwaysStartsWithoutAsking() {
        var watch = CallWatch(ownBundleID: own)
        #expect(
            watch.micUsers([slack], rules: [slack.bundleID: .always])
                == [.start(call(slack, .slackHuddle))])
        #expect(watch.asking == nil)
    }

    @Test func neverStaysSilentButTheMenuStillOffersIt() {
        var watch = CallWatch(ownBundleID: own)
        #expect(watch.micUsers([zoom], rules: [zoom.bundleID: .never]) == [])
        #expect(watch.calls == [call(zoom, .zoom)])
    }

    @Test func aBrowserWithoutACallServiceIsAskedAboutUnderTheBrowsersRule() {
        var watch = CallWatch(ownBundleID: own)
        let plain = call(chrome, nil)
        #expect(watch.micUsers([chrome], rules: [:]) == [.ask(plain)])
        #expect(watch.calls.map(\.name) == ["Google Chrome Call"])
        #expect(plain.ruleKey == "com.google.Chrome")
        let rules: [String: CallRule] = ["com.google.Chrome": .never]
        var never = CallWatch(ownBundleID: own)
        #expect(never.micUsers([chrome], rules: rules) == [])
        var meetInIt = CallWatch(ownBundleID: own)
        #expect(
            meetInIt.micUsers([chromeOnMeet], rules: rules) == [.ask(call(chromeOnMeet, .meet))])
    }

    @Test func aBrowserOnAMeetTabIsAskedAboutAsMeetAndItsRuleIsMeets() {
        var watch = CallWatch(ownBundleID: own)
        let meet = call(chromeOnMeet, .meet)
        #expect(watch.micUsers([chromeOnMeet], rules: [:]) == [.ask(meet)])
        #expect(meet.name == "Google Meet Call")
        #expect(meet.ruleKey == "meet")
        var other = CallWatch(ownBundleID: own)
        #expect(other.micUsers([chromeOnMeet], rules: ["meet": .always]) == [.start(meet)])
    }

    @Test func dictationIsNeverACall() {
        var watch = CallWatch(ownBundleID: own)
        let awaaz = User(bundleID: own, name: "Awaaz")
        let dev = User(bundleID: own + ".dev", name: "Awaaz Dev")
        #expect(watch.micUsers([awaaz, dev], rules: [:]) == [])
        #expect(watch.calls.isEmpty)
    }

    @Test func aRecorderIsNeverACall() {
        var watch = CallWatch(
            ownBundleID: own, recorders: ["com.granola.app", "ai.krisp.krispMac"])
        let notes = User(bundleID: "com.granola.app", name: "Granola")
        let filter = User(bundleID: "ai.krisp.krispmac", name: "Krisp")
        #expect(watch.micUsers([notes, filter], rules: [:]) == [])
        #expect(watch.calls.isEmpty)
    }

    @Test func anAppOffTheTableIsAskedAboutUnderItsOwnName() {
        var watch = CallWatch(ownBundleID: own)
        #expect(watch.micUsers([parley], rules: [:]) == [.ask(call(parley, nil))])
        #expect(watch.calls.map(\.name) == ["Parley Call"])
        #expect(call(parley, nil).ruleKey == parley.bundleID)
    }

    @Test func anAppNotYetHoldingTheMicrophoneTwoSecondsIsOfferedButNotAskedOrStarted() {
        var watch = CallWatch(ownBundleID: own)
        let fresh = User(bundleID: parley.bundleID, name: parley.name, isSteady: false)
        #expect(watch.micUsers([fresh], rules: [:]) == [])
        #expect(watch.micUsers([fresh], rules: [parley.bundleID: .always]) == [])
        #expect(watch.calls.map(\.name) == ["Parley Call"])
        #expect(watch.micUsers([], rules: [:]) == [])
        #expect(watch.micUsers([parley], rules: [:]) == [.ask(call(parley, nil))])
    }

    // ADR 0017 D34
    @Test func aMicUserIsNotSteadyUntilItSaysSo() {
        var watch = CallWatch(ownBundleID: own)
        let unsaid = User(bundleID: parley.bundleID, name: parley.name)
        #expect(!unsaid.isSteady)
        #expect(watch.micUsers([unsaid], rules: [:]) == [])
        #expect(watch.calls.map(\.name) == ["Parley Call"])
    }

    // ADR 0017 D35
    @Test func aBrowserCallWithNoServiceIsAskedAboutUnderAlwaysAndTakesNoAlways() {
        var watch = CallWatch(ownBundleID: own)
        let plain = call(chrome, nil)
        #expect(watch.micUsers([chrome], rules: [chrome.bundleID: .always]) == [.ask(plain)])
        #expect(!watch.takesAlways(plain))
        var meetInIt = CallWatch(ownBundleID: own)
        let meet = call(chromeOnMeet, .meet)
        #expect(
            meetInIt.micUsers([chromeOnMeet], rules: [chrome.bundleID: .always]) == [.ask(meet)])
        #expect(meetInIt.takesAlways(meet))
        var app = CallWatch(ownBundleID: own)
        #expect(app.micUsers([parley], rules: [:]) == [.ask(call(parley, nil))])
        #expect(app.takesAlways(call(parley, nil)))
    }

    // ADR 0017 D34
    @Test func aCallSteadyWhileAnotherIsAskedAboutIsAskedOnceThatAskCloses() {
        var watch = CallWatch(ownBundleID: own)
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        #expect(watch.micUsers([zoom], rules: [:]) == [.ask(zoomCall)])
        #expect(watch.micUsers([zoom, parley], rules: [:]) == [])
        #expect(watch.answered(zoomCall, rules: [:]) == [.ask(parleyCall)])
        #expect(watch.asking == parleyCall)
        #expect(watch.answered(parleyCall, rules: [:]) == [])
    }

    // ADR 0017 D34
    @Test func aCallWaitingIsAskedWhenTheAskShowingEndsIsTakenBackOrItsAppQuits() {
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        var ends = CallWatch(ownBundleID: own)
        _ = ends.micUsers([zoom], rules: [:])
        _ = ends.micUsers([zoom, parley], rules: [:])
        #expect(ends.micUsers([parley], rules: [:]) == [.grace(zoomCall)])
        #expect(ends.graceEnded(zoomCall, rules: [:]) == [.ended(zoomCall), .ask(parleyCall)])
        var never = CallWatch(ownBundleID: own)
        _ = never.micUsers([zoom], rules: [:])
        _ = never.micUsers([zoom, parley], rules: [:])
        #expect(
            never.micUsers([zoom, parley], rules: [zoom.bundleID: .never])
                == [.withdraw(zoomCall), .ask(parleyCall)])
        var quits = CallWatch(ownBundleID: own)
        _ = quits.micUsers([zoom], rules: [:])
        _ = quits.micUsers([zoom, parley], rules: [:])
        #expect(quits.quit(zoom.bundleID, rules: [:]) == [.ended(zoomCall), .ask(parleyCall)])
    }

    // ADR 0017 D34
    @Test func aCallWaitingOnAnAskIsAskedOnlyWhileItHoldsTheMicrophoneUnderItsRule() {
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        var gone = CallWatch(ownBundleID: own)
        _ = gone.micUsers([zoom], rules: [:])
        _ = gone.micUsers([zoom, parley], rules: [:])
        #expect(gone.micUsers([zoom], rules: [:]) == [.grace(parleyCall)])
        #expect(gone.answered(zoomCall, rules: [:]) == [])
        #expect(gone.asking == nil)
        let meetInSafari = User(
            bundleID: "com.apple.Safari", name: "Safari", isBrowser: true, tab: .meet,
            isSteady: true)
        var never = CallWatch(ownBundleID: own)
        _ = never.micUsers([chromeOnMeet], rules: [:])
        _ = never.micUsers([chromeOnMeet, meetInSafari], rules: [:])
        #expect(never.answered(call(chromeOnMeet, .meet), rules: ["meet": .never]) == [])
        #expect(never.asking == nil)
    }

    // ADR 0017 D34
    @Test func keepingACallAsksNoneWaitingUnlessItsMeetingNeverStarts() {
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        var kept = CallWatch(ownBundleID: own)
        _ = kept.micUsers([zoom], rules: [:])
        _ = kept.micUsers([zoom, parley], rules: [:])
        #expect(kept.answered(zoomCall, keeps: true, rules: [:]) == [])
        #expect(kept.micUsers([zoom, parley], rules: [:]) == [])
        #expect(kept.meeting(isRunning: true, rules: [:]) == [])
        #expect(kept.meeting(isRunning: false, rules: [:]) == [])
        #expect(kept.micUsers([zoom, parley], rules: [:]) == [])
        var failed = CallWatch(ownBundleID: own)
        _ = failed.micUsers([zoom], rules: [:])
        _ = failed.micUsers([zoom, parley], rules: [:])
        #expect(failed.answered(zoomCall, keeps: true, rules: [:]) == [])
        #expect(failed.meeting(isRunning: false, rules: [:]) == [.ask(parleyCall)])
    }

    // ADR 0017 D34
    @Test func aCallWaitingThatLetsGoOfTheMicrophoneForAMomentIsAskedOnceItHoldsItAgain() {
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        let parleyBack = User(bundleID: parley.bundleID, name: parley.name)
        var after = CallWatch(ownBundleID: own)
        _ = after.micUsers([zoom], rules: [:])
        #expect(after.micUsers([zoom, parley], rules: [:]) == [])
        #expect(after.micUsers([zoom], rules: [:]) == [.grace(parleyCall)])
        #expect(after.micUsers([zoom, parleyBack], rules: [:]) == [.resume(parleyCall)])
        #expect(after.answered(zoomCall, rules: [:]) == [])
        #expect(after.micUsers([zoom, parley], rules: [:]) == [.ask(parleyCall)])
        var during = CallWatch(ownBundleID: own)
        _ = during.micUsers([zoom], rules: [:])
        _ = during.micUsers([zoom, parley], rules: [:])
        _ = during.micUsers([zoom], rules: [:])
        #expect(during.answered(zoomCall, rules: [:]) == [])
        #expect(
            during.micUsers([zoom, parley], rules: [:]) == [.resume(parleyCall), .ask(parleyCall)])
    }

    // ADR 0017 D34
    @Test func anAlwaysStartThatFailsAsksTheCallsWaitingAndThoseThatHeldTheMicrophoneMeanwhile() {
        let zoomCall = call(zoom, .zoom)
        let parleyCall = call(parley, nil)
        let rules: [String: CallRule] = [slack.bundleID: .always]
        var watch = CallWatch(ownBundleID: own)
        #expect(watch.micUsers([zoom], rules: rules) == [.ask(zoomCall)])
        #expect(watch.micUsers([zoom, slack], rules: rules) == [])
        #expect(watch.micUsers([zoom, slack, parley], rules: rules) == [])
        #expect(watch.answered(zoomCall, rules: rules) == [.start(call(slack, .slackHuddle))])
        #expect(watch.micUsers([zoom, slack, parley, chromeOnMeet], rules: rules) == [])
        #expect(watch.asking == nil, "nothing is asked while the start is under way")
        #expect(watch.meeting(isRunning: false, rules: rules) == [.ask(parleyCall)])
        #expect(watch.answered(parleyCall, rules: rules) == [.ask(call(chromeOnMeet, .meet))])
    }

    // ADR 0017 D34
    @Test func theCallWaitingIsAskedUnderTheRulesAsTheyStandWhenItsTurnComes() {
        let zoomCall = call(zoom, .zoom)
        let never: [String: CallRule] = [parley.bundleID: .never]
        var ends = CallWatch(ownBundleID: own)
        _ = ends.micUsers([zoom], rules: [:])
        _ = ends.micUsers([zoom, parley], rules: [:])
        _ = ends.micUsers([parley], rules: [:])
        #expect(ends.graceEnded(zoomCall, rules: never) == [.ended(zoomCall)])
        var quits = CallWatch(ownBundleID: own)
        _ = quits.micUsers([zoom], rules: [:])
        _ = quits.micUsers([zoom, parley], rules: [:])
        #expect(quits.quit(zoom.bundleID, rules: never) == [.ended(zoomCall)])
        var failed = CallWatch(ownBundleID: own)
        _ = failed.micUsers([zoom], rules: [:])
        _ = failed.micUsers([zoom, parley], rules: [:])
        _ = failed.answered(zoomCall, keeps: true, rules: [:])
        #expect(failed.meeting(isRunning: false, rules: never) == [])
    }

    @Test func aSecondCallAppWhileOneRecordsStartsNoSecondMeeting() {
        var watch = CallWatch(ownBundleID: own)
        let rules: [String: CallRule] = [zoom.bundleID: .always, slack.bundleID: .always]
        #expect(watch.micUsers([zoom], rules: rules) == [.start(call(zoom, .zoom))])
        #expect(watch.micUsers([zoom, slack], rules: rules) == [])
        #expect(watch.meeting(isRunning: true, rules: [:]) == [])
        #expect(watch.micUsers([zoom, slack, chromeOnMeet], rules: [:]) == [])
    }

    @Test func twoCallsAtOnceShowOneAsk() {
        var watch = CallWatch(ownBundleID: own)
        #expect(watch.micUsers([zoom, slack], rules: [:]) == [.ask(call(slack, .slackHuddle))])
    }

    @Test func aCallEndsOnlyOnceItsGraceRunsOutOffTheMicrophone() {
        var watch = CallWatch(ownBundleID: own)
        let zoomCall = call(zoom, .zoom)
        _ = watch.micUsers([zoom], rules: [:])
        #expect(watch.micUsers([], rules: [:]) == [.grace(zoomCall)])
        #expect(watch.micUsers([], rules: [:]) == [])
        #expect(watch.asking == zoomCall)
        #expect(watch.graceEnded(zoomCall, rules: [:]) == [.ended(zoomCall)])
        #expect(watch.asking == nil)
        #expect(watch.graceEnded(zoomCall, rules: [:]) == [])
        #expect(watch.micUsers([zoom], rules: [:]) == [.ask(zoomCall)])
    }

    @Test func aCallBackOnTheMicrophoneInsideItsGraceGoesOnUnasked() {
        var watch = CallWatch(ownBundleID: own)
        let zoomCall = call(zoom, .zoom)
        _ = watch.micUsers([zoom], rules: [:])
        watch.answered(zoomCall, rules: [:])
        #expect(watch.micUsers([], rules: [:]) == [.grace(zoomCall)])
        #expect(watch.micUsers([zoom], rules: [:]) == [.resume(zoomCall)])
        #expect(watch.graceEnded(zoomCall, rules: [:]) == [])
        #expect(watch.micUsers([zoom], rules: [:]) == [])
    }

    @Test func anAskIsTakenBackWhenARecordingStarts() {
        var watch = CallWatch(ownBundleID: own)
        _ = watch.micUsers([zoom], rules: [:])
        #expect(watch.meeting(isRunning: true, rules: [:]) == [.withdraw(call(zoom, .zoom))])
    }

    @Test func aMeetingStillStartingHoldsAsksBack() {
        var watch = CallWatch(ownBundleID: own)
        _ = watch.meeting(isRunning: true, rules: [:])
        #expect(watch.micUsers([zoom], rules: [zoom.bundleID: .always]) == [])
        #expect(watch.asking == nil)
    }

    @Test func aCallStillOnTheMicrophoneAfterItsMeetingStopsIsNotAskedAgain() {
        var watch = CallWatch(ownBundleID: own)
        let zoomCall = call(zoom, .zoom)
        _ = watch.micUsers([zoom], rules: [:])
        watch.answered(zoomCall, rules: [:])
        _ = watch.meeting(isRunning: true, rules: [:])
        _ = watch.meeting(isRunning: false, rules: [:])
        #expect(watch.micUsers([zoom], rules: [:]) == [])
        #expect(watch.micUsers([], rules: [:]) == [.grace(zoomCall)])
        #expect(watch.graceEnded(zoomCall, rules: [:]) == [.ended(zoomCall)])
        #expect(watch.micUsers([zoom], rules: [:]) == [.ask(zoomCall)])
    }

    @Test func aTabMovingToAnotherServiceIsANewCallUnderItsRule() {
        var watch = CallWatch(ownBundleID: own)
        let chromeOnZoom = User(
            bundleID: "com.google.Chrome", name: "Google Chrome", isBrowser: true, tab: .zoom,
            isSteady: true)
        let meet = call(chromeOnMeet, .meet)
        let zoomTab = call(chromeOnZoom, .zoom)
        #expect(watch.micUsers([chromeOnMeet], rules: [:]) == [.ask(meet)])
        #expect(
            watch.micUsers([chromeOnZoom], rules: ["zoom": .always])
                == [.withdraw(meet), .grace(meet), .start(zoomTab)])
        #expect(watch.asking == nil)
    }

    @Test func anAskIsTakenBackWhenItsRuleBecomesNever() {
        var watch = CallWatch(ownBundleID: own)
        _ = watch.micUsers([zoom], rules: [:])
        #expect(
            watch.micUsers([zoom], rules: [zoom.bundleID: .never]) == [.withdraw(call(zoom, .zoom))]
        )
        #expect(watch.micUsers([zoom], rules: [:]) == [])
    }

    @Test func anAppThatQuitsEndsItsCallAtOnceAndARelaunchIsANewCall() {
        var watch = CallWatch(ownBundleID: own)
        let zoomCall = call(zoom, .zoom)
        _ = watch.micUsers([zoom], rules: [:])
        watch.answered(zoomCall, rules: [:])
        #expect(watch.micUsers([], rules: [:]) == [.grace(zoomCall)])
        #expect(watch.quit(zoom.bundleID, rules: [:]) == [.ended(zoomCall)])
        #expect(watch.graceEnded(zoomCall, rules: [:]) == [])
        #expect(watch.micUsers([zoom], rules: [:]) == [.ask(zoomCall)])
    }

    @Test func aCallServiceIsFoundFromItsTabsHost() {
        #expect(CallApps.service(atHost: "meet.google.com") == .meet)
        #expect(CallApps.service(atHost: "app.slack.com") == .slackHuddle)
        #expect(CallApps.service(atHost: "us06web.zoom.us") == .zoom)
        #expect(CallApps.service(atHost: "teams.microsoft.com") == .teams)
        #expect(CallApps.service(atHost: "docs.google.com") == nil)
        #expect(CallApps.service(atHost: "notzoom.us") == nil)
    }
}
