import Foundation
import Testing

@testable import AwaazAudio

// ADR 0003 D145
@Suite struct MuteDecisionTests {
    static let own: pid_t = 100
    static let awaaz = AudioProcess(
        object: 1, pid: own, bundleID: "com.razah.awaaz.dev", app: "com.razah.awaaz.dev",
        isPlaying: true)
    static let browser = AudioProcess(
        object: 2, pid: 200, bundleID: "net.imput.helium.helper", app: "net.imput.helium",
        isPlaying: true)
    static let quietBrowser = AudioProcess(
        object: 2, pid: 200, bundleID: "net.imput.helium.helper", app: "net.imput.helium",
        isPlaying: false)
    static let voiceOver = AudioProcess(
        object: 3, pid: 300, bundleID: "com.apple.VoiceOver", isPlaying: false)
    static let zoom = AudioProcess(
        object: 4, pid: 400, bundleID: "us.zoom.xos", app: "us.zoom.xos", isPlaying: true)

    @Test func aVideoOnTheSpeakersIsMutedWithEverythingButAwaazAndVoiceOver() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.browser, Self.voiceOver, Self.zoom],
            ownPID: Self.own, exceptions: [], calls: [])
        #expect(decision == .mute(sparing: [1, 3]))
    }

    @Test func anExceptedAppKeepsPlaying() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.browser, Self.voiceOver, Self.zoom],
            ownPID: Self.own, exceptions: ["us.zoom.xos"], calls: [])
        #expect(decision == .mute(sparing: [1, 3, 4]))
    }

    // ADR 0003 D223
    @Test func aVideoInHeadphonesIsMutedLikeOneOnTheSpeakers() {
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.awaaz, Self.browser, Self.voiceOver],
            ownPID: Self.own, exceptions: [], calls: ["us.zoom.xos"])
        #expect(decision == .mute(sparing: [1, 3]))
    }

    // ADR 0003 D223
    @Test func aCallInHeadphonesKeepsPlayingWhileAVideoGoesQuiet() {
        let video = AudioProcess(
            object: 9, pid: 900, bundleID: "com.example.player", app: "com.example.player",
            isPlaying: true)
        let microphone = AudioProcess(
            object: 10, pid: 201, bundleID: "net.imput.helium.helper", app: "net.imput.helium",
            isPlaying: false, isRecording: true)
        let decision = MuteDecision.decide(
            route: .headphones,
            processes: [Self.awaaz, Self.browser, microphone, Self.zoom, video],
            ownPID: Self.own, exceptions: [], calls: ["us.zoom.xos"])
        #expect(decision == .mute(sparing: [1, 2, 10, 4]))
    }

    // ADR 0003 D223
    @Test func aNeverMuteAppKeepsPlayingInHeadphones() {
        let music = AudioProcess(
            object: 11, pid: 1100, bundleID: "com.example.music", app: "com.example.music",
            isPlaying: true)
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.awaaz, music, Self.browser], ownPID: Self.own,
            exceptions: ["com.example.music"], calls: ["us.zoom.xos"])
        #expect(decision == .mute(sparing: [1, 11]))
    }

    // ADR 0003 D223
    @Test func aFaceTimeCallInHeadphonesKeepsPlayingWithItsMicrophoneOff() {
        let faceTime = AudioProcess(
            object: 12, pid: 1200, bundleID: "com.apple.avconferenced", isPlaying: true)
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.awaaz, faceTime, Self.browser], ownPID: Self.own,
            exceptions: [], calls: [])
        #expect(decision == .mute(sparing: [1, 12]))
    }

    // ADR 0003 D223
    @Test func aServiceListeningOutsideAnyAppKeepsNoPlayerGoing() {
        let listener = AudioProcess(
            object: 13, pid: 1300, bundleID: "com.example.listener", isPlaying: false,
            isRecording: true)
        let player = AudioProcess(
            object: 8, pid: 800, bundleID: "com.apple.WebKit.GPU", isPlaying: true)
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.awaaz, listener, player], ownPID: Self.own,
            exceptions: [], calls: [])
        #expect(decision == .mute(sparing: [1, 13]))
    }

    // ADR 0003 D223
    @Test func onlyACallInHeadphonesMutesNothing() {
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.awaaz, Self.zoom], ownPID: Self.own,
            exceptions: [], calls: ["us.zoom.xos"])
        #expect(decision == .skip(.onlyKeptPlaying))
    }

    // ADR 0003 D223
    @Test func aCallOnTheSpeakersIsMutedSoItIsNotTyped() {
        let tab = AudioProcess(
            object: 2, pid: 200, bundleID: "net.imput.helium.helper", app: "net.imput.helium",
            isPlaying: true, isRecording: true)
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.zoom, tab], ownPID: Self.own,
            exceptions: [], calls: ["us.zoom.xos"])
        #expect(decision == .mute(sparing: [1]))
    }

    // ADR 0003 D223
    @Test func awaazListeningDoesNotMakeItsOwnTakeACall() {
        let own = AudioProcess(
            object: 1, pid: Self.own, bundleID: "com.razah.awaaz.dev", app: "com.razah.awaaz.dev",
            isPlaying: false, isRecording: true)
        let decision = MuteDecision.decide(
            route: .headphones, processes: [own, Self.browser], ownPID: Self.own, exceptions: [],
            calls: [])
        #expect(decision == .mute(sparing: [1]))
    }

    @Test func nothingPlayingMutesNothing() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.quietBrowser], ownPID: Self.own,
            exceptions: [], calls: [])
        #expect(decision == .skip(.nothingPlaying))
    }

    // ADR 0003 D146
    @Test func onlyAnExceptedAppPlayingMutesNothing() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.zoom, Self.quietBrowser], ownPID: Self.own,
            exceptions: ["us.zoom.xos"], calls: [])
        #expect(decision == .skip(.onlyKeptPlaying))
    }

    // ADR 0003 D147
    @Test func aHelperBelongsToTheAppItRunsFrom() {
        let helper = AudioProcess(
            object: 5, pid: 500, bundleID: "company.thebrowser.browser.helper",
            app: "company.thebrowser.Browser", isPlaying: true)
        #expect(helper.belongs(to: "company.thebrowser.Browser"))
    }

    @Test func anIdMatchesItsOwnChildrenButNotALookalike() {
        let child = AudioProcess(
            object: 6, pid: 600, bundleID: "us.zoom.xos.helper", isPlaying: true)
        let lookalike = AudioProcess(
            object: 7, pid: 700, bundleID: "us.zoom.xosfake", isPlaying: true)
        #expect(child.belongs(to: "us.zoom.xos"))
        #expect(!lookalike.belongs(to: "us.zoom.xos"))
        #expect(!child.belongs(to: ""))
    }

    // ADR 0003 D148
    @Test func safariCoversWebKitsPlayer() {
        let webKit = AudioProcess(
            object: 8, pid: 800, bundleID: "com.apple.WebKit.GPU", isPlaying: true)
        #expect(webKit.belongs(to: "com.apple.Safari"))
        #expect(!webKit.belongs(to: "com.google.Chrome"))
    }

    @Test func aNestedHelperAppResolvesToTheOutermostApp() {
        let helper =
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(OtherAudioMuter.appPath(ofExecutable: helper) == "/Applications/Google Chrome.app")
        #expect(OtherAudioMuter.appPath(ofExecutable: "/usr/bin/afplay") == nil)
    }
}
