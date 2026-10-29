import AwaazCore
import AwaazSpeech
import CoreGraphics
import Testing

@testable import Awaaz

@Suite struct OnboardingTravelTests {
    private static let grants = OnboardingGrants(
        microphone: true, accessibility: true, hotkey: .fnGlobe, globeKey: .doNothing,
        speech: .installed)

    @Test("Set up travels forward")
    func setUpTravelsForward() {
        var flow = OnboardingFlow(mode: .firstLaunch)
        let moved = flow.advance(Self.grants)
        #expect(moved)
        #expect(flow.step == .permissions)
        #expect(flow.travel == .forward)
    }

    @Test("Continue after Back travels forward again")
    func continueAfterBackTravelsForward() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.back()
        let moved = flow.advance(Self.grants)
        #expect(moved)
        #expect(flow.step == .key)
        #expect(flow.travel == .forward)
    }

    @Test("Back travels back")
    func backTravelsBack() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.back()
        #expect(flow.step == .permissions)
        #expect(flow.travel == .back)
    }

    @Test("Skip travels forward")
    func skipTravelsForward() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.back()
        flow.advance(Self.grants)
        flow.advance(Self.grants)
        flow.skip()
        #expect(flow.step == .done)
        #expect(flow.travel == .forward)
    }

    @Test("the first take lands in place")
    func landingIsLanded() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.back()
        flow.advance(Self.grants)
        flow.advance(Self.grants)
        flow.land(take: "Hello there")
        #expect(flow.step == .done)
        #expect(flow.travel == .landed)
    }

    @Test("a refused button records no travel")
    func refusedChangesKeepTheTravel() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.back()
        let missing = OnboardingGrants(
            microphone: false, accessibility: true, hotkey: .fnGlobe, globeKey: .doNothing,
            speech: .installed)
        let moved = flow.advance(missing)
        #expect(!moved)
        #expect(flow.travel == .back)
        flow.skip()
        #expect(flow.step == .permissions)
        #expect(flow.travel == .back)
        flow.land(take: "Not here")
        #expect(flow.travel == .back)
    }

    @Test(
        "the step slides in the direction of travel",
        arguments: [
            (OnboardingTravel.forward, CGFloat(1)), (.back, -1), (.landed, 0),
        ])
    func slideFollowsTheTravel(travel: OnboardingTravel, slide: CGFloat) {
        #expect(travel.slide(reduceMotion: false) == slide)
    }

    @Test(
        "Reduce motion never slides",
        arguments: [OnboardingTravel.forward, .back, .landed])
    func reduceMotionCrossfades(travel: OnboardingTravel) {
        #expect(travel.slide(reduceMotion: true) == 0)
    }

    @Test("the landing never slides", arguments: [false, true])
    func landingNeverSlides(reduceMotion: Bool) {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.advance(Self.grants)
        flow.land(take: "Hello there")
        #expect(flow.travel.slide(reduceMotion: reduceMotion) == 0)
    }

    @Test("the landing keeps the try-it page, so the field is drawn once")
    func landingKeepsThePage() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.advance(Self.grants)
        #expect(flow.page == .tryIt)
        flow.land(take: "Hello there")
        #expect(flow.step == .done)
        #expect(flow.page == .tryIt)
    }

    @Test("Skip moves to a done page of its own")
    func skipChangesThePage() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        flow.advance(Self.grants)
        flow.skip()
        #expect(flow.page == .done)
    }

    @Test(
        "every other step is its own page", arguments: [OnboardingStep.welcome, .permissions, .key])
    func otherStepsArePages(step: OnboardingStep) {
        #expect(OnboardingFlow(mode: .firstLaunch, step: step).page == step)
    }

    @Test("the done step opened as a sample shows the landed page")
    func sampleDoneIsLanded() {
        #expect(OnboardingFlow(mode: .firstLaunch, step: .done, isSample: true).page == .tryIt)
    }
}
