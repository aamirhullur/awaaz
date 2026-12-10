import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D25
@Suite struct LiveSpeakersTests {
    typealias Label = LiveSpeakers.Label

    static func window(
        at offset: Double, _ voices: [(embedding: [Float], frames: Range<Int>)]
    ) -> WindowAnalysis {
        LiveVoicesTests.window(at: offset, voices)
    }

    @Test func aLineFollowsItsWindowsUntilEveryWindowOverItHasRunThenHolds() {
        var live = LiveVoices()
        var speakers = LiveSpeakers()
        live.take(Self.window(at: 0, [(LiveVoicesTests.ana, 2..<4)]))
        var shown = speakers.label(from: 1, to: 2, shown: nil, by: live)
        #expect(shown == Label(speaker: 1, holds: false), "the first window hears Ana")
        live.take(Self.window(at: 1, [(LiveVoicesTests.bo, 0..<2)]))
        live.take(Self.window(at: 1.5, [(LiveVoicesTests.bo, 0..<1)]))
        shown = speakers.label(from: 1, to: 2, shown: shown, by: live)
        #expect(
            shown == Label(speaker: 1, holds: false),
            "later windows hear Bo over more of the line, so it follows them, and Ana never kept 1")
        live.take(Self.window(at: 2, [(LiveVoicesTests.cy, 0..<4)]))
        shown = speakers.label(from: 1, to: 2, shown: shown, by: live)
        #expect(
            shown == Label(speaker: 1, holds: true),
            "a window starting at the line's end has run, so none still to come covers it")
        live.take(Self.window(at: 4, [(LiveVoicesTests.ana, 0..<4)]))
        let later = speakers.label(from: 4, to: 4.5, shown: nil, by: live)
        #expect(
            later?.speaker == 2,
            "a voice whose line never held took no number, so no Speaker is skipped")
    }

    @Test func aHeldLabelNeverChanges() {
        var live = LiveVoices()
        var speakers = LiveSpeakers()
        live.take(Self.window(at: 0, [(LiveVoicesTests.ana, 0..<4)]))
        live.take(Self.window(at: 2, [(LiveVoicesTests.bo, 0..<4)]))
        let held = Label(speaker: 5, holds: true)
        let kept = speakers.label(from: 0, to: 2, shown: held, by: live)
        #expect(kept == held)
        let first = speakers.label(from: 0, to: 2, shown: nil, by: live)
        #expect(first == Label(speaker: 1, holds: true))
        live.take(Self.window(at: 400, [(LiveVoicesTests.bo, 0..<4)]))
        #expect(live.voice(from: 0, to: 2) == nil, "who spoke then is let go")
        let after = speakers.label(from: 0, to: 2, shown: first, by: live)
        #expect(
            after == first,
            "the line keeps its label after the running sort forgets it")
    }

    @Test func numbersFollowTheOrderVoicesFirstLabelALine() {
        var live = LiveVoices()
        var speakers = LiveSpeakers()
        live.take(Self.window(at: 0, [(LiveVoicesTests.ana, 0..<2), (LiveVoicesTests.bo, 2..<4)]))
        live.take(Self.window(at: 2, []))
        let bo = speakers.label(from: 1, to: 2, shown: nil, by: live)
        let ana = speakers.label(from: 0, to: 1, shown: nil, by: live)
        let boAgain = speakers.label(from: 1.5, to: 2, shown: nil, by: live)
        #expect(
            bo?.speaker == 1,
            "Bo labels a line first, so Bo is Speaker 1 though Ana was heard first")
        #expect(ana?.speaker == 2)
        #expect(boAgain?.speaker == 1)
    }

    @Test func aLineNoWindowHeardReadsThemAndHoldsSo() {
        var live = LiveVoices()
        var speakers = LiveSpeakers()
        live.take(Self.window(at: 0, [(LiveVoicesTests.ana, 0..<2)]))
        let unheard = speakers.label(from: 1.2, to: 1.8, shown: nil, by: live)
        #expect(unheard == nil)
        live.take(Self.window(at: 2, []))
        let heard = speakers.label(from: 1.2, to: 1.8, shown: nil, by: live)
        #expect(
            heard == Label(speaker: nil, holds: true),
            "every window over it has run and none heard anyone")
    }

    @Test func nothingHoldsBeforeAWindowRuns() {
        #expect(!LiveVoices().hasHeard(through: 0))
        var live = LiveVoices()
        live.take(Self.window(at: 0, [(LiveVoicesTests.ana, 0..<4)]))
        #expect(live.hasHeard(through: 0))
        #expect(!live.hasHeard(through: 0.1))
    }

    static func heard(_ voice: [Float], for seconds: Double) -> LiveVoices {
        var live = LiveVoices()
        var at = 0.0
        while at < seconds {
            live.take(Self.window(at: at, [(voice, 0..<4)]))
            at += 2
        }
        return live
    }

    // ADR 0016 D26
    @Test func aSpeakerIsNamedByTheVoiceprintItMatchesOnceItHasSaidEnough() {
        let prints = [LiveVoicesTests.bo, LiveVoicesTests.ana]
        var speakers = LiveSpeakers()
        var live = Self.heard(LiveVoicesTests.anaAgain, for: 20)
        _ = speakers.label(from: 0, to: 2, shown: nil, by: live)
        let named1 = speakers.name(by: live, against: prints, taken: [])
        #expect(!named1, "20 s is too little")
        #expect(speakers.voiceprint(of: 1) == nil)
        live = Self.heard(LiveVoicesTests.anaAgain, for: 40)
        let named2 = speakers.name(by: live, against: prints, taken: [])
        #expect(named2)
        #expect(speakers.voiceprint(of: 1) == 1)
        let named3 = speakers.name(by: live, against: prints, taken: [])
        #expect(!named3, "named once")
        #expect(speakers.voiceprint(of: 1) == 1, "and keeps the name")
    }

    // ADR 0016 D26
    @Test func aVoiceprintTakenOrNotNearEnoughNamesNoOne() {
        let live = Self.heard(LiveVoicesTests.anaAgain, for: 40)
        var taken = LiveSpeakers()
        _ = taken.label(from: 0, to: 2, shown: nil, by: live)
        let named4 = taken.name(by: live, against: [LiveVoicesTests.ana], taken: [0])
        #expect(!named4)
        let ana = Self.heard(LiveVoicesTests.ana, for: 40)
        var far = LiveSpeakers()
        _ = far.label(from: 0, to: 2, shown: nil, by: ana)
        let named = far.name(by: ana, against: [LiveVoicesTests.nearAna], taken: [])
        #expect(!named, "0.35 away is a question, not a name")
    }

    // ADR 0016 D26
    @Test func aVoiceThatLabelsNoLineIsNeverNamed() {
        let live = Self.heard(LiveVoicesTests.ana, for: 40)
        var speakers = LiveSpeakers()
        let named5 = speakers.name(by: live, against: [LiveVoicesTests.ana], taken: [])
        #expect(!named5)
    }
}
