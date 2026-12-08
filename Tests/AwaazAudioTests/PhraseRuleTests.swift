import Testing

@testable import AwaazAudio

@Suite struct PhraseRuleTests {
    private static let speech: Float = 0.0316
    private static let murmur: Float = 0.0018
    private static let quiet: Float = 0.0003

    private enum Sound {
        case speech(Int)
        case murmur(Int)
        case quiet(Int)
    }

    private struct Heard: Equatable {
        let at: Int
        let event: PhraseRule.Event
    }

    private func play(_ sounds: [Sound], into rule: inout PhraseRule) -> [Heard] {
        var heard: [Heard] = []
        for sound in sounds {
            let (rms, voiced, count): (Float, Bool, Int) =
                switch sound {
                case .speech(let count): (Self.speech, true, count)
                case .murmur(let count): (Self.murmur, true, count)
                case .quiet(let count): (Self.quiet, false, count)
                }
            for _ in 0..<count {
                let at = rule.count
                heard += rule.add(rms: rms, voiced: voiced).map { Heard(at: at, event: $0) }
            }
        }
        return heard
    }

    private func play(_ sounds: [Sound]) -> [PhraseRule.Event] {
        var rule = PhraseRule()
        return play(sounds, into: &rule).map(\.event)
    }

    // ADR 0003 D210
    @Test func aPhraseOpensOnItsSpeechWithAPadBeforeItsFirstVoice() {
        var rule = PhraseRule()
        let heard = play([.quiet(20), .murmur(3), .speech(30)], into: &rule)
        #expect(heard.first == Heard(at: 24, event: .opened(start: 10)))
        #expect(rule.isOpen)
    }

    @Test func aPauseAfterASecondOfVoiceEndsThePhraseAPadAfterItsLastVoice() {
        var rule = PhraseRule()
        let heard = play([.quiet(10), .speech(60), .quiet(29)], into: &rule)
        #expect(heard.map(\.event) == [.opened(start: 0)])
        let ended = play([.quiet(1)], into: &rule)
        #expect(ended.count == 1)
        #expect(ended.first?.at == 99)
        guard case .ended(let end, _) = ended.first?.event else {
            Issue.record("no end")
            return
        }
        #expect(end == 80)
    }

    @Test func underASecondOfVoiceAPauseKeepsItOpenAndMoreSpeechJoinsIt() {
        let events = play([.speech(25), .quiet(35), .speech(40), .quiet(31)])
        #expect(events.count == 2)
        #expect(events.first == .opened(start: 0))
        guard case .ended(let end, _) = events.last else {
            Issue.record("no end")
            return
        }
        #expect(end == 110)
    }

    @Test func aShortPhraseEndsAfterQuietLongerThanItsPause() {
        var rule = PhraseRule()
        #expect(play([.speech(25), .quiet(59)], into: &rule).map(\.event) == [.opened(start: 0)])
        let ended = play([.quiet(1)], into: &rule)
        guard case .ended(let end, _) = ended.first?.event else {
            Issue.record("a lone short phrase never ended")
            return
        }
        #expect(ended.first?.at == 84)
        #expect(end == 35)
        #expect(!rule.isOpen)
    }

    @Test func aLongPhraseWithShortDipsStaysOnePhrase() {
        var rule = PhraseRule()
        let minute = Array(repeating: [Sound.speech(25), .quiet(15)], count: 75).flatMap { $0 }
        #expect(play(minute, into: &rule).map(\.event) == [.opened(start: 0)])
        #expect(rule.isOpen)
        #expect(rule.close().count == 1)
    }

    // ADR 0003 D209
    @Test func aMurmurUnderTheSpeechFloorOpensNothingAndIsForgotten() {
        var rule = PhraseRule()
        #expect(play([.quiet(10), .murmur(100), .quiet(60)], into: &rule).isEmpty)
        #expect(rule.settled == rule.count - 10)
        #expect(rule.close().isEmpty)
    }

    @Test func aBreakEndsTheOpenPhraseWhereTheTrackStops() {
        var rule = PhraseRule()
        _ = play([.quiet(5), .speech(30)], into: &rule)
        let ended = rule.close()
        guard case .ended(let end, let level) = ended.first, ended.count == 1 else {
            Issue.record("the break did not end the phrase")
            return
        }
        #expect(end == 35)
        #expect(abs(level - Self.speech) < 0.0001)
        let after = play([.speech(10)], into: &rule)
        #expect(after.first?.event == .opened(start: 35), "no pad reaches back across a break")
    }

    @Test func aBreakOpensAndEndsAPhraseThatSpokeOnlyInItsLastPartialGroup() {
        var rule = PhraseRule()
        _ = play([.quiet(10), .murmur(5), .speech(2)], into: &rule)
        #expect(!rule.isOpen)
        let events = rule.close()
        #expect(events.count == 2)
        #expect(events.first == .opened(start: 0))
        guard case .ended(let end, _) = events.last else {
            Issue.record("no end")
            return
        }
        #expect(end == 17)
    }

    @Test func aPhrasesLevelIsItsVoicesOnly() {
        let events = play([.quiet(30), .speech(30), .quiet(20), .speech(30), .quiet(40)])
        guard case .ended(_, let level) = events.last else {
            Issue.record("no end")
            return
        }
        #expect(abs(level - Self.speech) < 0.0001)
    }

    @Test func theOpenLevelIsKnownWhileThePhraseGoesOn() {
        var rule = PhraseRule()
        #expect(rule.openLevel == nil)
        _ = play([.speech(20)], into: &rule)
        #expect(abs((rule.openLevel ?? 0) - Self.speech) < 0.0001)
    }

    // ADR 0003 D209
    @Test func noPhraseOpensBeforeTheSettledBucket() {
        var rule = PhraseRule()
        let pattern: [Sound] = [
            .quiet(37), .murmur(4), .quiet(9), .speech(3), .murmur(20), .quiet(70), .speech(80),
            .quiet(12), .murmur(6), .speech(40), .quiet(31), .speech(13), .quiet(3), .speech(4),
            .quiet(65), .murmur(30), .speech(30), .quiet(100),
        ]
        var settled = rule.settled
        var opened = 0
        for sound in pattern {
            let (rms, voiced, count): (Float, Bool, Int) =
                switch sound {
                case .speech(let count): (Self.speech, true, count)
                case .murmur(let count): (Self.murmur, true, count)
                case .quiet(let count): (Self.quiet, false, count)
                }
            for _ in 0..<count {
                for case .opened(let start) in rule.add(rms: rms, voiced: voiced) {
                    opened += 1
                    #expect(start >= settled)
                }
                #expect(rule.settled >= settled)
                settled = rule.settled
            }
        }
        #expect(opened == 4)
    }

    // ADR 0003 D209
    @Test func aPadLoudEnoughToOpenThePhraseStillSaysItOpened() {
        var rule = PhraseRule()
        var events: [PhraseRule.Event] = []
        for _ in 0..<10 {
            events += rule.add(rms: 0.005, voiced: false)
        }
        events += rule.add(rms: Self.speech, voiced: true)
        events += play([.quiet(70)], into: &rule).map(\.event)
        #expect(events.first == .opened(start: 0))
        #expect(events.count == 2)
        guard case .ended(let end, _) = events.last else {
            Issue.record("no end")
            return
        }
        #expect(end == 21)
    }

    // ADR 0003 D210
    @Test func exactlyASecondOfVoiceEndsAtThePause() {
        var rule = PhraseRule()
        let heard = play([.speech(50), .quiet(30)], into: &rule)
        #expect(heard.map(\.at) == [4, 79])
        guard case .ended(let end, _) = heard.last?.event else {
            Issue.record("a second of voice did not end at its pause")
            return
        }
        #expect(end == 60)
        #expect(Int((Double(end) * PhraseRule.bucket * 16_000).rounded()) == 19_200)
    }

    // ADR 0003 D209
    @Test func aGroupExactlyAtTheSpeechFloorOpensAPhrase() throws {
        let floor = try #require(Self.atTheFloor)
        var rule = PhraseRule()
        var events: [PhraseRule.Event] = []
        for _ in 0..<5 {
            events += rule.add(rms: floor, voiced: true)
        }
        #expect(events == [.opened(start: 0)])
    }

    private static let atTheFloor: Float? = {
        func group(_ rms: Float) -> Float {
            var power: Float = 0
            for _ in 0..<5 {
                power += rms * rms
            }
            return AudioLevel.decibels((power / 5).squareRoot())
        }
        var below: Float = 0.003_162_277_6
        var above = below
        for _ in 0..<100_000 {
            if group(below) == AudioLevel.speechFloor { return below }
            if group(above) == AudioLevel.speechFloor { return above }
            below = below.nextDown
            above = above.nextUp
        }
        return nil
    }()
}
