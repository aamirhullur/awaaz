import AwaazCore
import AwaazSpeech
import Foundation
import Testing

@testable import Awaaz

@Suite struct OnboardingFlowTests {
    private static func grants(
        microphone: Bool = true, accessibility: Bool = true, hotkey: Settings.Hotkey = .fnGlobe,
        globeKey: GlobeKeyUsage? = .doNothing
    ) -> OnboardingGrants {
        OnboardingGrants(
            microphone: microphone, accessibility: accessibility, hotkey: hotkey,
            globeKey: globeKey, speech: .installed)
    }

    @Test(
        "Continue on the permissions step needs both grants",
        arguments: [
            (false, false, false), (true, false, false), (false, true, false), (true, true, true),
        ])
    func permissionsNeedBothGrants(microphone: Bool, accessibility: Bool, expected: Bool) {
        let flow = OnboardingFlow(mode: .firstLaunch, step: .permissions)
        let grants = Self.grants(microphone: microphone, accessibility: accessibility)
        #expect(flow.canContinue(grants) == expected)
    }

    @Test("the speech model does not hold up Continue")
    func speechDoesNotBlock() {
        var grants = Self.grants()
        grants.speech = .downloading
        #expect(OnboardingFlow(mode: .firstLaunch, step: .permissions).canContinue(grants))
        grants.speech = nil
        #expect(OnboardingFlow(mode: .firstLaunch, step: .permissions).canContinue(grants))
    }

    @Test(
        "Fn needs the Globe key at Do Nothing on the key step",
        arguments: [
            (GlobeKeyUsage?.some(.doNothing), true),
            (.showEmojiAndSymbols, false),
            (.changeInputSource, false),
            (.startDictation, false),
            (.systemDefault, false),
            (nil, false),
        ])
    func fnNeedsDoNothing(globeKey: GlobeKeyUsage?, expected: Bool) {
        let flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        #expect(flow.canContinue(Self.grants(globeKey: globeKey)) == expected)
        #expect(flow.showsGlobeRow(Self.grants(globeKey: globeKey)))
    }

    @Test(
        "Right Option never waits for the Globe key",
        arguments: [GlobeKeyUsage?.some(.doNothing), .showEmojiAndSymbols, .systemDefault, nil])
    func rightOptionIgnoresTheGlobeKey(globeKey: GlobeKeyUsage?) {
        let flow = OnboardingFlow(mode: .firstLaunch, step: .key)
        let grants = Self.grants(hotkey: .rightOption, globeKey: globeKey)
        #expect(flow.canContinue(grants))
        #expect(!flow.showsGlobeRow(grants))
    }

    @Test("Continue does not move past a step whose rule is unmet")
    func advanceFollowsTheRule() {
        var flow = OnboardingFlow(mode: .firstLaunch)
        var moved = flow.advance(Self.grants(microphone: false))
        #expect(moved)
        #expect(flow.step == .permissions)
        moved = flow.advance(Self.grants(microphone: false))
        #expect(!moved)
        #expect(flow.step == .permissions)
        moved = flow.advance(Self.grants(globeKey: .systemDefault))
        #expect(moved)
        #expect(flow.step == .key)
        moved = flow.advance(Self.grants(globeKey: .systemDefault))
        #expect(!moved)
        moved = flow.advance(Self.grants())
        #expect(moved)
        #expect(flow.step == .tryIt)
    }

    @Test("the try-it step has no Continue: it completes on a landed take")
    func tryItCompletesItself() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .tryIt)
        #expect(!flow.canContinue(Self.grants()))
        let moved = flow.advance(Self.grants())
        #expect(!moved)
        #expect(flow.step == .tryIt)
        flow.text = "Hello there."
        flow.land(take: "Hello there")
        #expect(flow.step == .done)
        #expect(flow.hasLanded)
        #expect(flow.text == "Hello there.")
    }

    @Test("a take that has not reached the field lands with its own text")
    func landedTextFallsBackToTheTake() {
        #expect(OnboardingFlow.landedText(field: "", take: "From the store.") == "From the store.")
        #expect(
            OnboardingFlow.landedText(field: "  \n", take: "From the store.") == "From the store.")
        #expect(
            OnboardingFlow.landedText(field: "In the field.", take: "Other.") == "In the field.")
        #expect(OnboardingFlow.landedText(field: "", take: nil) == "")
    }

    @Test("landing does nothing away from the try-it step")
    func landOnlyOnTryIt() {
        for step in OnboardingStep.allCases where step != .tryIt {
            var flow = OnboardingFlow(mode: .firstLaunch, step: step)
            flow.land(take: "Hello")
            #expect(flow.step == step)
            #expect(!flow.hasLanded)
        }
    }

    @Test("a new newest take made since the step appeared is the landed take")
    func newTakeDetection() {
        let arrived = Date(timeIntervalSince1970: 1_000)
        let old = UUID()
        let new = UUID()
        #expect(
            OnboardingFlow.isNewTake(
                baseline: old, newestID: new, newestStartedAt: arrived.addingTimeInterval(2),
                arrivedAt: arrived))
        #expect(
            OnboardingFlow.isNewTake(
                baseline: nil, newestID: new, newestStartedAt: arrived.addingTimeInterval(2),
                arrivedAt: arrived))
        #expect(
            !OnboardingFlow.isNewTake(
                baseline: old, newestID: old, newestStartedAt: arrived.addingTimeInterval(2),
                arrivedAt: arrived))
        #expect(
            !OnboardingFlow.isNewTake(
                baseline: old, newestID: nil, newestStartedAt: nil, arrivedAt: arrived))
        // The store opening late and listing an older take is not a landing.
        #expect(
            !OnboardingFlow.isNewTake(
                baseline: nil, newestID: new, newestStartedAt: arrived.addingTimeInterval(-60),
                arrivedAt: arrived))
    }

    @Test(
        "with the store closed, the field going from empty to words is the landing",
        arguments: [
            ("", "Hello", true),
            (" ", "Hello", true),
            ("", " \n", false),
            ("Hi", "Hi there", false),
            ("", "", false),
        ])
    func firstText(old: String, new: String, expected: Bool) {
        #expect(OnboardingFlow.isFirstText(old: old, new: new) == expected)
    }

    @Test("Skip is only on the try-it step and goes to done with the field empty")
    func skip() {
        for step in OnboardingStep.allCases {
            let flow = OnboardingFlow(mode: .firstLaunch, step: step)
            #expect(flow.showsSkip == (step == .tryIt))
        }
        var flow = OnboardingFlow(mode: .firstLaunch, step: .tryIt)
        flow.text = "half a sentence"
        flow.skip()
        #expect(flow.step == .done)
        #expect(flow.text.isEmpty)
        #expect(!flow.hasLanded)
        var elsewhere = OnboardingFlow(mode: .firstLaunch, step: .key)
        elsewhere.skip()
        #expect(elsewhere.step == .key)
    }

    @Test("Back is on the permissions and key steps only and goes one step back")
    func back() {
        for step in OnboardingStep.allCases {
            var flow = OnboardingFlow(mode: .firstLaunch, step: step)
            let hasBack = step == .permissions || step == .key
            #expect(flow.showsBack == hasBack)
            flow.back()
            #expect(flow.step == (hasBack ? step.previous : step))
        }
    }

    @Test("the done step has no way back to the try-it step")
    func noBackFromDone() {
        var flow = OnboardingFlow(mode: .firstLaunch, step: .tryIt)
        flow.land(take: "First take.")
        #expect(flow.step == .done)
        flow.back()
        #expect(flow.step == .done)
        #expect(flow.text == "First take.")
        #expect(flow.hasLanded)
    }

    @Test("the progress line shows on every step of the full flow but the welcome")
    func progress() {
        for step in OnboardingStep.allCases {
            #expect(
                OnboardingFlow(mode: .firstLaunch, step: step).showsProgress == (step != .welcome))
        }
        #expect(!OnboardingFlow(mode: .somethingChanged).showsProgress)
    }

    // MARK: Something changed

    @Test("Something changed is the permissions step alone, with no Back, Skip or progress")
    func somethingChangedChrome() {
        var flow = OnboardingFlow(mode: .somethingChanged, step: .done)
        #expect(flow.step == .permissions)
        #expect(!flow.showsBack)
        #expect(!flow.showsSkip)
        #expect(!flow.marksCompleted)
        let moved = flow.advance(Self.grants())
        #expect(!moved)
        flow.back()
        flow.skip()
        #expect(flow.step == .permissions)
    }

    @Test(
        "Something changed enables Done once every shown row is done",
        arguments: [
            (true, true, Settings.Hotkey.fnGlobe, GlobeKeyUsage?.some(.doNothing), true),
            (false, true, .fnGlobe, .doNothing, false),
            (true, false, .fnGlobe, .doNothing, false),
            (true, true, .fnGlobe, .showEmojiAndSymbols, false),
            (true, true, .fnGlobe, nil, false),
            (true, true, .rightOption, .showEmojiAndSymbols, true),
            (false, true, .rightOption, .doNothing, false),
        ])
    func somethingChangedDone(
        microphone: Bool, accessibility: Bool, hotkey: Settings.Hotkey, globeKey: GlobeKeyUsage?,
        expected: Bool
    ) {
        let flow = OnboardingFlow(mode: .somethingChanged)
        let grants = Self.grants(
            microphone: microphone, accessibility: accessibility, hotkey: hotkey,
            globeKey: globeKey)
        #expect(flow.canContinue(grants) == expected)
    }

    @Test("Something changed shows the Globe key row while Fn is not at Do Nothing, then keeps it")
    func somethingChangedGlobeRow() {
        var flow = OnboardingFlow(mode: .somethingChanged)
        #expect(!flow.showsGlobeRow(Self.grants()))
        #expect(!flow.showsGlobeRow(Self.grants(hotkey: .rightOption, globeKey: .systemDefault)))
        let needed = Self.grants(globeKey: .showEmojiAndSymbols)
        #expect(flow.showsGlobeRow(needed))
        flow.note(needed)
        let fixed = Self.grants()
        #expect(flow.showsGlobeRow(fixed))
        #expect(flow.canContinue(fixed))
    }

    @Test("Something changed shows the speech model only while it is missing, then keeps it")
    func somethingChangedSpeechRow() {
        var flow = OnboardingFlow(mode: .somethingChanged)
        var grants = Self.grants()
        #expect(!flow.showsSpeechRow(grants))
        grants.speech = .notInstalled
        #expect(flow.showsSpeechRow(grants))
        #expect(flow.canContinue(grants))
        flow.note(grants)
        grants.speech = .installed
        #expect(flow.showsSpeechRow(grants))
    }

    // MARK: Starting

    @Test("a showing starts from the launch argument, then the defaults flag")
    func start() {
        #expect(OnboardingFlow.start(launch: nil, completed: false).mode == .firstLaunch)
        #expect(OnboardingFlow.start(launch: nil, completed: false).step == .welcome)
        #expect(OnboardingFlow.start(launch: nil, completed: true).mode == .somethingChanged)
        let full = OnboardingFlow.start(launch: .full, completed: true)
        #expect(full.mode == .firstLaunch)
        #expect(full.step == .welcome)
        #expect(full.marksCompleted)
        let sample = OnboardingFlow.start(launch: .step(.key), completed: true)
        #expect(sample.mode == .firstLaunch)
        #expect(sample.step == .key)
        #expect(sample.isSample)
        #expect(!sample.marksCompleted)
    }

    @Test("the sample done step shows the sample sentence as landed")
    func sampleDone() {
        let flow = OnboardingFlow.start(launch: .step(.done), completed: false)
        #expect(flow.text == OnboardingFlow.sampleSentence)
        #expect(flow.hasLanded)
        #expect(OnboardingFlow.start(launch: .step(.tryIt), completed: false).text.isEmpty)
    }

    @Test(
        "the launch shows the window while a grant is missing or the flow was never completed",
        arguments: [
            (false, true, OnboardingLaunch?.none, false),
            (true, true, nil, true),
            (false, false, nil, true),
            (false, true, .full, true),
            (false, true, .step(.done), true),
        ])
    func showsAtLaunch(
        permissionsMissing: Bool, completed: Bool, launch: OnboardingLaunch?, expected: Bool
    ) {
        #expect(
            OnboardingFlow.showsAtLaunch(
                permissionsMissing: permissionsMissing, completed: completed, launch: launch)
                == expected)
    }
}
