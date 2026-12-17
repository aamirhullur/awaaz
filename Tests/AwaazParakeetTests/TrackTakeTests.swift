import AwaazCore
import AwaazSpeech
import Foundation
import Testing

@testable import AwaazParakeet

private struct Spoken: Equatable {
    let text: String
    let start: Double
    let end: Double
}

private struct Said {
    let start: Double
    let end: Double
    let words: [Spoken]

    var keys: [String] { words.map { $0.text.lowercased().filter(\.isLetter) } }
}

private enum Script {
    static let gaps = [0.1, 0.12, 0.35, 0.1, 0.18, 0.5, 0.11, 0.25, 0.1, 0.4]

    static func name(_ index: Int) -> String {
        var letters = ""
        var rest = index
        repeat {
            letters.append(Character(UnicodeScalar(UInt8(97 + rest % 26))))
            rest /= 26
        } while rest > 0
        return "w" + letters
    }

    static func phrase(
        from start: Double, to end: Double, first: Int = 0, period: Bool = true
    )
        -> Said
    {
        var words: [Spoken] = []
        var at = start + 0.2
        var index = first
        while at + 0.3 <= end - 0.2 {
            words.append(Spoken(text: name(index), start: at, end: at + 0.3))
            at += 0.3 + gaps[index % gaps.count]
            index += 1
        }
        if period, let last = words.popLast() {
            words.append(Spoken(text: last.text + ".", start: last.start, end: last.end))
        }
        return Said(start: start, end: words.last.map { $0.end + 0.2 } ?? end, words: words)
    }
}

private struct Engine {
    var said: [Said]
    var lags: [Double] = [0.04]
    var context = 0.0
    private(set) var runs: [TrackTake.Window] = []

    init(_ said: [Said], lags: [Double] = [0.04]) {
        self.said = said
        self.lags = lags
    }

    mutating func hear(_ window: TrackTake.Window) -> HeardPiece {
        let lag = lags[runs.count % lags.count]
        runs.append(window)
        let length = Double(window.samples.count) / TrackTake.sampleRate
        let words = said.flatMap(\.words).filter {
            $0.start >= window.start && $0.end <= window.end
        }
        return HeardPiece(
            words: words.map {
                HeardPiece.Word(
                    text: $0.start - window.start >= context ? $0.text : $0.text + "?",
                    start: min($0.start + lag - window.start, length),
                    end: min($0.end + lag - window.start, length), confidence: 0.9)
            })
    }
}

private struct Call {
    var take = TrackTake()
    var engine: Engine
    var at = 0.0
    var hears = true
    private(set) var segments: [(segment: TrackTake.Segment, at: Double)] = []
    private var pending: [(at: Double, change: (inout TrackTake) -> Void)] = []

    init(_ said: [Said], lags: [Double] = [0.04]) {
        engine = Engine(said, lags: lags)
        for phrase in said {
            pending.append((phrase.start + 0.3, { $0.open(at: phrase.start) }))
            pending.append((phrase.end + 0.4, { $0.end(at: phrase.end) }))
        }
        pending.sort { $0.at < $1.at }
    }

    var words: [String] { segments.flatMap { $0.segment.words.map(\.text) } }
    var keys: [String] { words.map { $0.lowercased().filter(\.isLetter) } }

    mutating func play(to end: Double, step: Double = 1) {
        while at < end - 1e-9 {
            let next = min(end, at + step)
            take.add(
                [Float](repeating: 0, count: Int(((next - at) * TrackTake.sampleRate).rounded())),
                at: at)
            at = next
            while let change = pending.first, change.at <= at {
                pending.removeFirst()
                change.change(&take)
            }
            if hears { hearAll() }
        }
    }

    mutating func hearAll(limit: Int = 200) {
        var given = 0
        while let window = take.next {
            given += 1
            guard given <= limit else {
                Issue.record("next kept giving windows with no new audio")
                return
            }
            if let segment = take.heard(engine.hear(window), in: window) {
                segments.append((segment, at))
            }
        }
    }
}

private func silence(_ seconds: Double) -> [Float] {
    [Float](repeating: 0, count: Int((seconds * TrackTake.sampleRate).rounded()))
}

private func heard(_ words: [(String, Double, Double)], in window: TrackTake.Window) -> HeardPiece {
    HeardPiece(
        words: words.map {
            HeardPiece.Word(
                text: $0.0, start: $0.1 - window.start, end: $0.2 - window.start, confidence: 0.9)
        })
}

@Suite struct TrackTakeTests {
    // ADR 0002 D185
    @Test func aPhrasesEndMakesEveryWordFinalInOneWindow() throws {
        let said = Script.phrase(from: 3, to: 6)
        var call = Call([said])
        call.play(to: 8)
        #expect(call.engine.runs.count == 1)
        let window = try #require(call.engine.runs.first)
        #expect(window.kind == .last)
        #expect(abs(window.end - said.end) < 0.001)
        #expect(window.start <= said.start - 2)
        let segment = try #require(call.segments.first?.segment)
        #expect(call.segments.count == 1)
        #expect(segment.words.map(\.text) == said.words.map(\.text))
        #expect(abs(segment.start - said.start) < 0.001 && abs(segment.end - said.end) < 0.001)
        #expect(segment.words.allSatisfy { $0.start >= segment.start && $0.end <= segment.end })
        #expect(call.take.isEmpty && call.take.unsettled == nil)
    }

    // ADR 0002 D188
    @Test func theNextPhraseIsHeardWithTheOneBeforeAndKeepsOnlyItsOwnWords() throws {
        let first = Script.phrase(from: 1, to: 4)
        let second = Script.phrase(from: 5, to: 8, first: 20)
        var call = Call([first, second])
        call.play(to: 10)
        let window = try #require(call.engine.runs.last)
        #expect(window.start < first.end, "the end of the phrase before is heard as context")
        #expect(abs(window.start - (second.start - RollingPass.context)) < 0.001)
        #expect(
            call.segments.map(\.segment.words.count) == [first.words.count, second.words.count])
        #expect(call.keys == first.keys + second.keys)
        #expect((call.segments.last?.segment.start ?? 0) >= first.end)
    }

    @Test(arguments: [13.0, 25.0, 40.0, 75.0])
    func aLongPhraseTurnsFinalInStepsLosingAndDoublingNoWord(seconds: Double) throws {
        let said = Script.phrase(from: 2, to: 2 + seconds)
        var call = Call([said])
        call.play(to: said.end + 3)
        #expect(call.words == said.words.map(\.text))
        let rolling = call.engine.runs.filter { $0.kind == .rolling }
        #expect(rolling.count >= Int(seconds / 15))
        #expect(call.segments.count >= Int(seconds / 15) + 1)
        #expect(call.engine.runs.allSatisfy { $0.samples.count <= RollingPass.windowSamples })
        for (made, next) in zip(call.segments, call.segments.dropFirst()) {
            #expect(abs(made.segment.end - next.segment.start) < 0.001, "segments tile the phrase")
        }
        for (segment, at) in call.segments.dropLast() {
            let last = try #require(segment.words.last)
            #expect(last.end <= at - RollingPass.forcedCutMargin + 0.05)
        }
    }

    @Test func wordsWhoseEmissionMovesBetweenWindowsAreKeptOnce() {
        let said = Script.phrase(from: 1, to: 50)
        let more = Script.phrase(from: 51, to: 55, first: 200)
        var call = Call([said, more], lags: [0.04, 0.12, 0.0, 0.1])
        call.play(to: 58)
        #expect(call.keys == said.keys + more.keys)
    }

    // ADR 0002 D186
    @Test func anEngineThatFellBehindHearsALongPhraseInSeveralWindowsAfterItEnds() {
        let said = Script.phrase(from: 1, to: 41)
        let after = Script.phrase(from: 43, to: 45, first: 100)
        var call = Call([said, after])
        call.hears = false
        call.play(to: 47)
        #expect(call.engine.runs.isEmpty)
        call.hearAll()
        #expect(call.keys == said.keys + after.keys)
        let ends = call.engine.runs.filter { $0.kind != .rolling }
        #expect(ends.filter { $0.kind == .part }.count >= 2)
        #expect(
            ends.allSatisfy {
                $0.samples.count <= TrackTake.endWindow
            })
    }

    // ADR 0002 D187
    @Test func aSkipEndsThePhraseThereAndTheNextIsHeardWithNoContextBeforeIt() throws {
        let cut = Script.phrase(from: 1, to: 9, period: false)
        let next = Script.phrase(from: 12.5, to: 15, first: 50)
        var call = Call([cut, next])
        call.play(to: 6)
        call.take.cut(at: 5)
        call.hearAll()
        let kept = Said(start: cut.start, end: 5, words: cut.words.filter { $0.end <= 5 }).keys
        #expect(call.keys == kept)
        call.at = 12
        call.play(to: 17)
        #expect(call.keys == kept + next.keys)
        let window = try #require(call.engine.runs.last)
        #expect(window.start >= 12, "no audio from before the skip")
    }

    @Test func aSkipThatReachesBackPastAPhrasesStartForgetsIt() {
        let said = Script.phrase(from: 4, to: 7)
        var call = Call([said])
        call.play(to: 6)
        call.take.cut(at: 3.5)
        call.at = 9
        call.play(to: 12)
        #expect(call.segments.isEmpty)
        #expect(call.engine.runs.isEmpty)
        #expect(call.take.isEmpty)
    }

    // ADR 0002 D187
    @Test func aMarkArrivingWithinThePauseNeverFindsCommittedWordsAfterIt() {
        let said = Script.phrase(from: 1, to: 60)
        var call = Call([said])
        call.play(to: 63, step: 0.2)
        #expect(call.segments.count >= 4)
        for (segment, at) in call.segments {
            #expect(segment.words.allSatisfy { $0.start < at - 0.6 })
        }
    }

    @Test func theUnsettledTimeMovesWithEachCommit() throws {
        let said = Script.phrase(from: 2, to: 40)
        var call = Call([said])
        call.play(to: 3)
        #expect(call.take.unsettled == said.start)
        call.play(to: 20)
        let last = try #require(call.segments.last?.segment)
        #expect(call.take.unsettled == last.end)
        call.play(to: 43)
        #expect(call.take.unsettled == nil)
    }

    @Test func aShortGapIsHeardAsSilenceAndALongOneBreaksTheChain() throws {
        var take = TrackTake()
        take.add([Float](repeating: 0.1, count: 48_000), at: 0)
        take.add([Float](repeating: 0.2, count: 48_000), at: 3.05)
        take.open(at: 1)
        take.end(at: 5)
        let window = try #require(take.next)
        #expect(window.start == 0)
        #expect(window.samples.count == 80_000)
        #expect(window.samples[50_000] == 0.2 && window.samples[48_400] == 0)
        _ = take.heard(HeardPiece(words: []), in: window)
        take.add([Float](repeating: 0.3, count: 32_000), at: 7)
        take.open(at: 7.2)
        take.end(at: 8.5)
        let after = try #require(take.next)
        #expect(after.start == 7)
        #expect(after.samples.allSatisfy { $0 == 0.3 })
    }

    @Test func aPhraseWithNoWordsStillTurnsFinalAsAStretch() throws {
        var take = TrackTake()
        take.add([Float](repeating: 0, count: 64_000), at: 0)
        take.open(at: 1)
        take.end(at: 3)
        let window = try #require(take.next)
        let made = take.heard(HeardPiece(words: []), in: window)
        let segment = try #require(made)
        #expect(segment.words.isEmpty)
        #expect(segment.start == 1 && segment.end == 3)
        #expect(take.isEmpty)
    }

    @Test func betweenPhrasesItHoldsOneWindowOfAudio() {
        var take = TrackTake()
        for second in 0..<120 {
            take.add([Float](repeating: 0, count: 16_000), at: Double(second))
        }
        #expect(take.seconds <= RollingPass.window + 1)
        #expect(take.next == nil)
    }

    @Test func aFailedEndLosesOnlyItsPhrase() throws {
        let lost = Script.phrase(from: 1, to: 4)
        let heard = Script.phrase(from: 5, to: 8, first: 30)
        var call = Call([lost, heard])
        call.hears = false
        call.play(to: 10)
        let failed = try #require(call.take.next)
        #expect(abs(call.take.drop(failed) - (lost.end - lost.start)) < 0.001)
        call.hearAll()
        #expect(call.keys == heard.keys)
    }

    // ADR 0017 D2
    @Test func aTakeOverItsLimitDropsItsOldestPhrasesUntilItFits() {
        let first = Script.phrase(from: 1, to: 4)
        let second = Script.phrase(from: 30, to: 33, first: 30)
        let third = Script.phrase(from: 60, to: 63, first: 60)
        var call = Call([first, second, third])
        call.hears = false
        call.play(to: 66)
        let lost = call.take.hold(atMost: 20)
        #expect(call.take.seconds <= 20)
        let said = (first.end - first.start) + (second.end - second.start)
        #expect(abs(lost - said) < 0.001)
        call.hearAll()
        #expect(call.keys == third.keys)
    }

    // ADR 0017 D2
    @Test func anOpenPhraseOverTheLimitKeepsItsNewestWindow() {
        let said = Script.phrase(from: 1, to: 60)
        var call = Call([said])
        call.hears = false
        call.play(to: 40)
        let lost = call.take.hold(atMost: 5)
        #expect(lost > 20)
        #expect(call.take.seconds < RollingPass.window + RollingPass.context + 0.1)
        #expect(call.take.hold(atMost: 5) == 0, "nothing newer than one window can go")
    }

    // ADR 0002 D156
    @Test func aPhraseAfterASentenceEndStartsWithACapital() throws {
        let first = Script.phrase(from: 1, to: 4)
        let second = Script.phrase(from: 5, to: 8, first: 20)
        var call = Call([first, second])
        call.play(to: 10)
        let opening = try #require(call.segments.last?.segment.words.first)
        #expect(opening.text == "W" + second.words[0].text.dropFirst())
    }

    // ADR 0002 D185
    @Test func aLongPhraseTheEngineHearsNothingInMovesOnAsAudioArrives() {
        var take = TrackTake()
        take.add(silence(17), at: 0)
        take.open(at: 0)
        var given = 0
        while let window = take.next, given < 50 {
            given += 1
            _ = take.heard(HeardPiece(words: []), in: window)
        }
        #expect(given < 50, "next gave the same window again with no new audio")
        for second in 17..<90 {
            take.add(silence(1), at: Double(second))
            var step = 0
            while let window = take.next, step < 50 {
                step += 1
                given += 1
                _ = take.heard(HeardPiece(words: []), in: window)
            }
            #expect(step < 50, "next gave the same window again at \(second) s")
        }
        #expect(given < 60)
        #expect((take.unsettled ?? 0) >= 90 - RollingPass.window - RollingPass.cutAfter)
        #expect(take.seconds < 2 * RollingPass.window)
    }

    // ADR 0002 D185
    @Test func aLongPhraseWithNoGapBetweenItsWordsMovesOnLosingAndDoublingNoWord() {
        var words: [Spoken] = []
        var at = 1.2
        while at + 0.3 <= 59.8 {
            words.append(Spoken(text: Script.name(words.count), start: at, end: at + 0.3))
            at += 0.3
        }
        let said = Said(start: 1, end: 60, words: words)
        var call = Call([said])
        call.play(to: 64, step: 0.5)
        #expect(call.keys == said.keys)
        #expect(call.engine.runs.count < 60)
        #expect(call.engine.runs.allSatisfy { $0.samples.count <= RollingPass.windowSamples })
    }

    // ADR 0002 D187
    @Test func whatTheEngineHeardFromAudioASkipThenCutIsNeverKept() throws {
        var take = TrackTake()
        take.add(silence(9), at: 0)
        take.open(at: 5)
        take.end(at: 8)
        let given = try #require(take.next)
        #expect(given.end > 7.9)
        take.cut(at: 7.9)
        let late = heard(
            [("Keep", 5.5, 5.8), ("this", 6.0, 6.3), ("dictated", 7.88, 7.96)], in: given)
        let stale = take.heard(late, in: given)
        #expect(stale == nil, "the result came from audio the skip cut")
        #expect(take.drop(given) == 0)
        let again = try #require(take.next)
        #expect(again.end <= 7.9 + 1 / TrackTake.sampleRate)
        let made = take.heard(
            heard([("Keep", 5.5, 5.8), ("this", 6.0, 6.3)], in: again), in: again)
        #expect(made?.words.map(\.text) == ["Keep", "this"])
        #expect(take.isEmpty)
    }

    @Test func aSkipAfterTheWindowsEndLeavesWhatTheEngineHeard() throws {
        var take = TrackTake()
        take.add(silence(4), at: 0)
        take.open(at: 1)
        take.end(at: 3)
        let given = try #require(take.next)
        take.add(silence(2), at: 4)
        take.cut(at: 5)
        let made = take.heard(heard([("Fine", 1.5, 1.8)], in: given), in: given)
        #expect(made?.words.map(\.text) == ["Fine"])
    }

    // ADR 0002 D186
    @Test func aShortLastWordTheEngineEmitsInThePaddingIsKept() throws {
        var take = TrackTake()
        take.add(silence(1), at: 10)
        take.open(at: 10)
        take.end(at: 11)
        let window = try #require(take.next)
        #expect(window.start == 10 && window.end == 11)
        let piece = UnifiedRecognizer.piece(
            of: [
                TokenTiming(token: " Yes", tokenId: 0, startTime: 0.2, endTime: 0.5, confidence: 1),
                TokenTiming(
                    token: " sir", tokenId: 0, startTime: 1.12, endTime: 1.2, confidence: 1),
            ], lasting: 1)
        #expect(piece.words.last?.start == 1 && piece.words.last?.end == 1)
        let made = take.heard(piece, in: window)
        #expect(made?.words.map(\.text) == ["Yes", "sir"])
        #expect(made?.words.last.map { $0.start == 11 && $0.end == 11 } == true)
    }

    // ADR 0002 D188
    @Test func aRepeatedWordJustAfterARollingCommitIsKept() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        let first = take.heard(
            heard(
                [
                    ("Get", 9.0, 9.3), ("ready", 9.35, 9.7), ("go", 9.8, 10.0), ("go", 10.3, 10.5),
                    ("now", 10.7, 11.0),
                ], in: rolling), in: rolling)
        #expect(first?.words.map(\.text) == ["Get", "ready", "go"])
        take.add(silence(1), at: 12)
        take.end(at: 12.9)
        let last = try #require(take.next)
        #expect(last.kind == .last)
        let second = take.heard(
            heard(
                [
                    ("got", 9.0, 9.3), ("red", 9.35, 9.7), ("go", 10.3, 10.5), ("now", 10.7, 11.0),
                    ("then.", 11.2, 11.5),
                ], in: last), in: last)
        #expect(second?.words.map(\.text) == ["go", "now", "then."])
    }

    @Test func aWordHeardAgainAtTheSeamIsNotKeptTwice() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        _ = take.heard(
            heard(
                [("Get", 9.0, 9.3), ("ready", 9.35, 9.7), ("go", 9.8, 10.0), ("now", 10.6, 10.9)],
                in: rolling),
            in: rolling)
        take.add(silence(1), at: 12)
        take.end(at: 12.9)
        let last = try #require(take.next)
        let second = take.heard(
            heard([("got", 9.0, 9.3), ("go", 9.9, 10.05), ("now", 10.6, 10.9)], in: last), in: last)
        #expect(second?.words.map(\.text) == ["now"])
    }

    // ADR 0002 D188
    @Test func aKeptWordTheNextWindowHearsAsTwoPiecesAtOneStartIsNotKeptAgain() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        let first = take.heard(
            heard(
                [("Get", 9.0, 9.3), ("ready", 9.35, 9.7), ("go", 9.8, 9.82), ("now", 10.1, 10.4)],
                in: rolling),
            in: rolling)
        #expect(first?.words.map(\.text) == ["Get", "ready", "go"])
        take.add(silence(1), at: 12)
        take.end(at: 12.9)
        let last = try #require(take.next)
        let second = take.heard(
            heard(
                [
                    ("Get", 9.0, 9.3), ("ready", 9.35, 9.7), ("g", 9.88, 9.9), ("o", 9.88, 9.95),
                    ("now", 10.1, 10.4),
                ], in: last),
            in: last)
        #expect(
            second?.words.map(\.text) == ["now"], "the second piece of the kept word is not kept")
    }

    // ADR 0003 D196
    @Test func audioThatResumesExactlyTheLongestFillLaterIsHeardAsSilence() {
        var take = TrackTake()
        take.add(silence(3), at: 0)
        take.add(silence(1), at: 3.1)
        #expect(take.seconds == 4.1)
        var broken = TrackTake()
        broken.add(silence(3), at: 0)
        broken.add(silence(1), at: 3.1 + 2 / TrackTake.sampleRate)
        #expect(broken.seconds == 4)
    }

    // ADR 0002 D185
    @Test func aShortPhraseIsHeardWithTheTwoSecondsBeforeIt() throws {
        var take = TrackTake()
        for second in 0..<21 {
            take.add(silence(1), at: Double(second))
        }
        take.open(at: 20)
        take.end(at: 20.5)
        let window = try #require(take.next)
        #expect(window.kind == .last)
        #expect(abs(window.start - (20 - RollingPass.context)) < 1 / TrackTake.sampleRate)
        #expect(abs(window.end - 20.5) < 1 / TrackTake.sampleRate)
    }

    // ADR 0002 D185
    @Test func aWordThatCrossesAPartsMarginIsHeardWholeByTheNextWindow() throws {
        let said = [("Hold", 0.5, 0.8), ("on", 12.8, 13.12)]
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        var kept = take.heard(heard([said[0]], in: rolling), in: rolling)?.words ?? []
        #expect(kept.isEmpty, "one word has no gap to commit at")
        take.add(silence(3.1), at: 12)
        let part = try #require(take.next)
        #expect(part.kind == .part && part.end < 15)
        kept += take.heard(heard(said, in: part), in: part)?.words ?? []
        take.end(at: 13.32)
        var given = 0
        while let window = take.next, given < 10 {
            given += 1
            let inside = said.filter { $0.1 >= window.start && $0.2 <= window.end }
            kept += take.heard(heard(inside, in: window), in: window)?.words ?? []
        }
        #expect(kept.map(\.text) == ["Hold", "on"])
    }

    // ADR 0002 D188
    @Test func aWordEmittedInTheLastWindowsPaddingIsNotKeptAgainByTheNextPhrase() throws {
        var take = TrackTake()
        take.add(silence(2.2), at: 0)
        take.open(at: 0.8)
        take.end(at: 2.2)
        let first = try #require(take.next)
        #expect(first.kind == .last && first.end == 2.2)
        let made = take.heard(heard([("Yes", 1.0, 1.4), ("sir", 2.2, 2.2)], in: first), in: first)
        #expect(made?.words.map(\.text) == ["Yes", "sir"])
        take.add(silence(1.4), at: 2.2)
        take.open(at: 2.4)
        take.end(at: 3.4)
        let second = try #require(take.next)
        #expect(second.start <= 1.8, "the next phrase hears the word's audio as context")
        let next = take.heard(
            heard([("Yes", 1.0, 1.4), ("sir", 2.48, 2.5), ("now", 2.6, 3.2)], in: second),
            in: second)
        #expect(next?.words.map(\.text) == ["now"])
    }

    // ADR 0002 D188
    @Test func aWordSaidThreeTimesAcrossARollingCommitIsKeptByItsPlaceNotItsText() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        let first = take.heard(
            heard(
                [
                    ("ready", 9.0, 9.35), ("go", 9.4, 9.6), ("go", 9.64, 9.8),
                    ("go", 10.1, 10.3), ("now", 10.5, 10.8),
                ], in: rolling), in: rolling)
        #expect(first?.words.map(\.text) == ["ready", "go", "go"])
        take.add(silence(1), at: 12)
        take.end(at: 11.1)
        let last = try #require(take.next)
        #expect(last.kind == .last)
        let second = take.heard(
            heard([("go", 9.7, 9.86), ("go", 10.0, 10.2), ("now", 10.5, 10.8)], in: last),
            in: last)
        #expect(
            second?.words.map(\.text) == ["go", "now"],
            "a word placed up to half the gap earlier in the next window is still kept, and the one before it is not kept again"
        )
    }

    // ADR 0002 D185
    @Test func aWordEndingExactlyAtTheMarginIsCommitted() throws {
        var take = TrackTake()
        let first = 16_708.0 / TrackTake.sampleRate
        take.add(silence(RollingPass.window), at: first)
        take.open(at: first)
        let window = try #require(take.next)
        #expect(window.kind == .part, "14 s or more not final is heard as a part")
        #expect(window.samples.count == RollingPass.windowSamples)
        let words = [
            HeardPiece.Word(text: "one", start: 12.46, end: 12.96, confidence: 0.9),
            HeardPiece.Word(text: "two", start: 13.3, end: 13.6, confidence: 0.9),
        ]
        let made = take.heard(HeardPiece(words: words), in: window)
        #expect(made?.words.map(\.text) == ["one"])
    }

    // ADR 0002 D187
    @Test func aCutExactlyAtAWindowsEndLeavesWhatTheEngineHeard() throws {
        var take = TrackTake()
        let first = 1 / TrackTake.sampleRate
        take.add(silence(15), at: first)
        take.open(at: first)
        let window = try #require(take.next)
        #expect(window.samples.count == RollingPass.windowSamples)
        take.cut(at: 239_361 / TrackTake.sampleRate)
        let made = take.heard(
            HeardPiece(words: [
                HeardPiece.Word(text: "Still", start: 1.0, end: 1.4, confidence: 0.9),
                HeardPiece.Word(text: "here", start: 2.0, end: 2.4, confidence: 0.9),
            ]), in: window)
        #expect(made?.words.isEmpty == false, "the cut took no audio the window holds")
    }

    // ADR 0002 D188
    @Test(arguments: [true, false])
    func aWordRightAfterAGapIsKeptWhicheverArrivesFirst(heardBeforeTheGap: Bool) throws {
        var take = TrackTake()
        take.add(silence(2), at: 0)
        take.open(at: 0.5)
        take.end(at: 2)
        let first = try #require(take.next)
        if heardBeforeTheGap {
            _ = take.heard(heard([("Hi", 1.0, 1.5)], in: first), in: first)
        }
        take.add(silence(1), at: 2.15)
        if !heardBeforeTheGap {
            _ = take.heard(heard([("Hi", 1.0, 1.5)], in: first), in: first)
        }
        take.open(at: 2.15)
        take.end(at: 3.15)
        let second = try #require(take.next)
        #expect(abs(second.start - 2.15) < 1 / TrackTake.sampleRate)
        let made = take.heard(heard([("there", 2.2, 2.6)], in: second), in: second)
        #expect(made?.words.map(\.text) == ["there"])
    }

    // ADR 0002 D188
    @Test func aSoftWordAtAPhrasesEndItsLastWindowMissedIsKeptOnceByTheNext() throws {
        var take = TrackTake()
        take.add(silence(3.4), at: 0)
        take.open(at: 1)
        take.end(at: 3)
        let first = try #require(take.next)
        #expect(first.kind == .last && first.end == 3)
        let made = take.heard(heard([("Yes", 1.2, 1.6), ("sure", 2.2, 2.6)], in: first), in: first)
        #expect(made?.words.map(\.text) == ["Yes", "sure"])
        take.add(silence(2), at: 3.4)
        take.open(at: 3.2)
        take.end(at: 4.6)
        let second = try #require(take.next)
        let next = take.heard(
            heard(
                [("Yes", 1.2, 1.6), ("sure", 2.28, 2.6), ("too", 2.9, 3.1), ("then", 3.4, 3.8)],
                in: second), in: second)
        #expect(next?.words.map(\.text) == ["too", "then"])
    }

    // ADR 0002 D188
    @Test func aSoftWordJustBeforeAPhrasesFirstVoiceIsKept() throws {
        var take = TrackTake()
        take.add(silence(6), at: 0)
        take.open(at: 1)
        take.end(at: 3)
        let first = try #require(take.next)
        _ = take.heard(heard([("Yes", 1.2, 1.6), ("sure", 2.2, 2.6)], in: first), in: first)
        take.open(at: 3.8)
        take.end(at: 5.2)
        let second = try #require(take.next)
        let made = take.heard(
            heard([("sure", 2.2, 2.6), ("so", 3.7, 3.9), ("then", 4.0, 4.5)], in: second),
            in: second)
        #expect(made?.words.map(\.text) == ["so", "then"])
    }

    // ADR 0002 D185
    @Test func aLongTurnsLineEndsAfterASentenceRatherThanAtAWiderGap() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        let made = take.heard(
            heard(
                [
                    ("We", 6.0, 6.3), ("ship", 6.4, 6.7), ("today.", 6.8, 7.2), ("Then", 7.5, 7.8),
                    ("we", 7.9, 8.1), ("wait", 8.7, 9.0), ("for", 9.1, 9.3), ("it", 10.6, 10.8),
                ], in: rolling), in: rolling)
        #expect(made?.words.map(\.text) == ["We", "ship", "today."])
    }

    // ADR 0002 D188
    @Test func aRollingCommitNeedsAGapTwiceTheJitter() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        let narrow = take.heard(
            heard([("Hold", 8.0, 8.4), ("the", 8.6, 8.8), ("line", 8.9, 9.3)], in: rolling),
            in: rolling)
        #expect(narrow == nil, "no gap is wide enough to commit at")
        take.add(silence(2), at: 12)
        let again = try #require(take.next)
        let wide = take.heard(
            heard([("Hold", 8.0, 8.4), ("the", 8.64, 8.8), ("line", 8.9, 9.3)], in: again),
            in: again)
        #expect(wide?.words.map(\.text) == ["Hold"])
    }

    // ADR 0002 D188
    @Test func twoWordsPlacedAtOneStartAreNeverSplitByAPartsCommit() throws {
        var take = TrackTake()
        take.open(at: 0)
        take.add(silence(17), at: 0)
        take.end(at: 16)
        let said = [("a", 12.5, 12.6), ("lot", 12.5, 12.9), ("more.", 13.0, 13.4)]
        var kept: [String] = []
        var given = 0
        while let window = take.next, given < 10 {
            given += 1
            let inside = said.filter { $0.1 >= window.start && $0.2 <= window.end }
            kept += take.heard(heard(inside, in: window), in: window)?.words.map(\.text) ?? []
        }
        #expect(given == 2, "a part, then the phrase's last window")
        #expect(kept == ["a", "lot", "more."])
    }

    // ADR 0002 D185
    @Test func aPartsFirstWordThatRunsPastItsMarginIsKept() throws {
        var take = TrackTake()
        take.open(at: 0)
        take.add(silence(17), at: 0)
        take.end(at: 16)
        var kept: [String] = []
        var given = 0
        while let window = take.next, given < 10 {
            given += 1
            let said = [("Mmm", 0.0, 13.0), ("right.", 13.2, 13.6)].filter {
                $0.1 >= window.start && $0.2 <= window.end
            }
            kept += take.heard(heard(said, in: window), in: window)?.words.map(\.text) ?? []
        }
        #expect(kept == ["Mmm", "right."])
    }

    // ADR 0002 D185
    @Test func aPhraseEndedAheadOfItsAudioWaitsForTheAudio() throws {
        var take = TrackTake()
        take.add(silence(2), at: 0)
        take.open(at: 0.5)
        take.end(at: 2.6)
        #expect(take.next == nil, "the audio up to the phrase's end has not come")
        take.add(silence(1), at: 2)
        let window = try #require(take.next)
        #expect(window.kind == .last && abs(window.end - 2.6) < 1 / TrackTake.sampleRate)
        let made = take.heard(
            heard([("Wait", 0.6, 1.0), ("here", 2.1, 2.5)], in: window), in: window)
        #expect(made?.words.map(\.text) == ["Wait", "here"])
    }

    // ADR 0002 D185
    @Test func aTrackThatEndedHearsItsLastPhraseWithTheAudioItHas() throws {
        var take = TrackTake()
        take.add(silence(2), at: 0)
        take.open(at: 0.5)
        take.end(at: 2.6)
        take.finish()
        let window = try #require(take.next)
        #expect(window.kind == .last && window.end == 2)
        var open = TrackTake()
        open.add(silence(2), at: 0)
        open.open(at: 0.5)
        open.finish()
        #expect(open.next?.end == 2, "the open phrase ends where the track did")
    }

    // ADR 0002 D185
    @Test func aWordJustAfterACommitIsHeardWithTheTwoSecondsBeforeIt() {
        let said = Script.phrase(from: 3, to: 40)
        var call = Call([said])
        call.engine.context = 1.5
        call.play(to: 43)
        #expect(call.engine.runs.filter { $0.kind == .rolling }.count >= 2)
        #expect(call.words == said.words.map(\.text))
    }

    // ADR 0002 D185
    @Test func aSentenceEndEarlyInALongTurnGivesWayToAWiderGapLater() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        var said = [("Sure.", 0.6, 1.0)]
        for step in 0..<20 {
            let start = 1.3 + 0.4 * Double(step)
            said.append(("go", start, start + 0.3))
        }
        said += [("then", 9.8, 10.1), ("we", 10.2, 10.5)]
        let made = take.heard(heard(said, in: rolling), in: rolling)
        #expect(made?.words.count == 21, "the line runs to the wide gap, not the early period")
        #expect(made.map { abs($0.end - 9.5) < 0.01 } == true)
    }

    // ADR 0002 D185
    @Test func aLongTurnsLineEndsInItsLaterHalfRatherThanAtAWiderGapEarly() throws {
        var take = TrackTake()
        take.add(silence(14), at: 0)
        take.open(at: 2)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        var said = [("so", 2.2, 2.5), ("we", 2.6, 2.9), ("shipped", 3.0, 3.5)]
        for step in 0..<12 {
            let start = 4.2 + 0.4 * Double(step)
            said.append(("go", start, start + 0.35))
        }
        said += [
            ("and", 9.3, 9.6), ("then", 10.0, 10.3), ("we", 10.35, 10.6), ("wait", 10.65, 11.0),
        ]
        let made = take.heard(heard(said, in: rolling), in: rolling)
        #expect(
            made?.words.map(\.text) == ["so", "we", "shipped"] + Array(repeating: "go", count: 12)
                + ["and"],
            "the line runs to the later gap, so its last word is not left waiting most of 12 s")
    }

    // ADR 0002 D185
    @Test func aGaplessTurnFromTheCallsStartMovesOnAt14SecondsAsOneWithContextDoes() throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let said = (0..<70).map { index in
            (Script.name(index), 0.2 * Double(index), 0.2 * Double(index) + 0.2)
        }
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        let tried = take.heard(heard(said.filter { $0.2 <= rolling.end }, in: rolling), in: rolling)
        #expect(tried == nil)
        take.add(silence(2), at: 12)
        let retry = try #require(take.next)
        #expect(retry.kind == .part, "the retry 14 s in moves on with no context before it too")
        let made = take.heard(heard(said.filter { $0.2 <= retry.end }, in: retry), in: retry)
        #expect(made?.words.first?.text == said[0].0)
    }

    // ADR 0002 D185
    @Test(arguments: ["today.\"", "today.)", "today?]", "today!'"])
    func aSentenceEndBeforeAClosingQuoteOrBracketEndsTheLine(mark: String) throws {
        var take = TrackTake()
        take.add(silence(12), at: 0)
        take.open(at: 0)
        let rolling = try #require(take.next)
        let made = take.heard(
            heard(
                [
                    ("We", 6.0, 6.3), ("ship", 6.4, 6.7), (mark, 6.8, 7.2), ("Then", 7.5, 7.8),
                    ("we", 7.9, 8.1), ("wait", 8.7, 9.0), ("for", 9.1, 9.3), ("it", 10.6, 10.8),
                ], in: rolling), in: rolling)
        #expect(made?.words.map(\.text) == ["We", "ship", mark])
    }

    // ADR 0002 D156
    @Test func aPhraseAfterAQuotedSentenceEndStartsWithACapital() throws {
        var take = TrackTake()
        take.add(silence(6), at: 0)
        take.open(at: 0.5)
        take.end(at: 2)
        take.open(at: 3)
        take.end(at: 5)
        let first = try #require(take.next)
        _ = take.heard(heard([("ship", 0.7, 1.0), ("today.\"", 1.1, 1.6)], in: first), in: first)
        let second = try #require(take.next)
        let made = take.heard(
            heard([("then", 3.2, 3.5), ("wait", 3.6, 4.0)], in: second), in: second)
        #expect(made?.words.first?.text == "Then")
    }

    // ADR 0002 D185
    @Test func aTrackThatEndsBeforeAnyAudioClosesItsOpenPhrase() throws {
        var take = TrackTake()
        take.open(at: 1)
        take.finish()
        let window = try #require(take.next)
        #expect(window.kind == .last && window.samples.isEmpty)
        #expect(take.heard(HeardPiece(words: []), in: window) == nil)
        #expect(take.isEmpty)
    }

    // ADR 0002 D185
    @Test func aLongPhraseEndedPastAudioThatStoppedTurnsFinalWithTheAudioItHas() {
        var take = TrackTake()
        take.open(at: 0)
        take.add(silence(20), at: 0)
        take.end(at: 60)
        take.finish()
        var kinds: [TrackTake.Window.Kind] = []
        var ends: [Double] = []
        while let window = take.next, kinds.count < 10 {
            kinds.append(window.kind)
            let said = [("Hold", 18.0, 18.4), ("on.", 18.5, 19.0)].filter {
                $0.1 >= window.start && $0.2 <= window.end
            }
            if let made = take.heard(heard(said, in: window), in: window) {
                ends.append(made.end)
                #expect(made.words.allSatisfy { $0.end <= made.end })
            }
        }
        #expect(kinds == [.part, .last])
        #expect(take.isEmpty)
        #expect(
            ends.last.map { abs($0 - 20) < 1 / TrackTake.sampleRate } == true,
            "the last stretch ends where the audio did, not at the phrase's end past it")
    }

    // ADR 0002 D188
    @Test(arguments: [-0.06, 0.06])
    func twoCloseWordsAPartCommitsBetweenAreKeptOnceWhenTheNextWindowMovesThem(
        by shift: Double
    )
        throws
    {
        var take = TrackTake()
        take.open(at: 0)
        take.add(silence(16), at: 0)
        let part = try #require(take.next)
        #expect(part.kind == .part)
        let said = [("go", 12.90, 12.95), ("now", 13.00, 13.30), ("then", 14.0, 14.4)]
        let inPart = said.filter { $0.2 <= part.end }
        var kept = take.heard(heard(inPart, in: part), in: part)?.words.map(\.text) ?? []
        take.add(silence(9.5), at: 16)
        let rolling = try #require(take.next)
        #expect(rolling.kind == .rolling)
        let moved =
            said.map { ($0.0, $0.1 + shift, $0.2 + shift) }
            + [("we", 18.0, 18.3), ("wait.", 19.0, 19.4), ("and", 21.0, 21.3)]
        let inRolling = moved.filter { $0.1 >= rolling.start && $0.2 <= rolling.end }
        kept += take.heard(heard(inRolling, in: rolling), in: rolling)?.words.map(\.text) ?? []
        #expect(kept == ["go", "now", "then", "we", "wait."])
    }

    // ADR 0002 D188
    @Test func aSoftWordRightAfterAPhrasesLastWordIsKeptByTheNextPhrase() throws {
        let said = [
            ("Wait", 0.7, 1.0), ("go", 1.1, 1.3), ("now", 1.35, 1.75), ("then", 2.1, 2.4),
        ]
        var take = TrackTake()
        take.add(silence(3), at: 0)
        take.open(at: 0.5)
        take.end(at: 1.5)
        take.open(at: 1.9)
        take.end(at: 2.6)
        var kept: [String] = []
        while let window = take.next, kept.count < 10 {
            let inside = said.filter { $0.1 >= window.start && $0.2 <= window.end }
            kept += take.heard(heard(inside, in: window), in: window)?.words.map(\.text) ?? []
        }
        #expect(kept == ["Wait", "go", "now", "then"])
    }

    // ADR 0002 D188
    @Test func aSoftWordMoreThanAPauseBeforeTheNextPhraseIsLost() throws {
        let said = [
            ("Wait", 0.7, 1.0), ("go", 1.1, 1.3), ("now", 1.35, 1.75), ("then", 2.4, 2.7),
        ]
        var take = TrackTake()
        take.add(silence(3.5), at: 0)
        take.open(at: 0.5)
        take.end(at: 1.5)
        take.open(at: 2.2)
        take.end(at: 2.9)
        var kept: [String] = []
        while let window = take.next, kept.count < 10 {
            let inside = said.filter { $0.1 >= window.start && $0.2 <= window.end }
            kept += take.heard(heard(inside, in: window), in: window)?.words.map(\.text) ?? []
        }
        #expect(kept.filter { $0 != "now" } == ["Wait", "go", "then"])
        withKnownIssue(
            "ADR 0002 D188: a soft word that no phrase's window held whole and that starts more than 0.6 s before the next phrase is lost"
        ) {
            #expect(kept.contains("now"))
        }
    }
}
