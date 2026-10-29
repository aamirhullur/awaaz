import Foundation
import Testing

@testable import AwaazAudio

/// A press mutes other audio only when the room can hear it and something worth muting plays,
/// never mutes awaaz itself or VoiceOver, and leaves the person's chosen apps playing, helpers
/// and all.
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
            ownPID: Self.own, exceptions: [])
        #expect(decision == .mute(sparing: [1, 3]))
    }

    @Test func anExceptedAppKeepsPlaying() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.browser, Self.voiceOver, Self.zoom],
            ownPID: Self.own, exceptions: ["us.zoom.xos"])
        #expect(decision == .mute(sparing: [1, 3, 4]))
    }

    @Test func headphonesAreNeverMuted() {
        let decision = MuteDecision.decide(
            route: .headphones, processes: [Self.browser], ownPID: Self.own, exceptions: [])
        #expect(decision == .skip(.headphones))
    }

    @Test func nothingPlayingMutesNothing() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.awaaz, Self.quietBrowser], ownPID: Self.own,
            exceptions: [])
        #expect(decision == .skip(.nothingPlaying))
    }

    /// An excepted app alone is what is playing: muting everything else would silence nothing.
    @Test func onlyAnExceptedAppPlayingMutesNothing() {
        let decision = MuteDecision.decide(
            route: .speakers, processes: [Self.zoom, Self.quietBrowser], ownPID: Self.own,
            exceptions: ["us.zoom.xos"])
        #expect(decision == .skip(.nothingPlaying))
    }

    /// Arc's helpers say "company.thebrowser.browser.helper", lowercase, which no prefix of the
    /// app's id matches: the app bundle they run from does (seen on 2026-10-26).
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

    /// Safari plays through WebKit's shared GPU process, which runs from no app.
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
