import AVFAudio
import Testing

@testable import AwaazAudio

// ADR 0003 D212
@Suite struct ZeroRunTests {
    static func buffer(seconds: Double, value: Float = 0, rate: Double = 16_000) -> AVAudioPCMBuffer
    {
        let frames = AVAudioFrameCount((seconds * rate).rounded())
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        pcm.frameLength = frames
        for index in 0..<Int(frames) {
            pcm.floatChannelData![0][index] = index == Int(frames) / 2 ? value : 0
        }
        return pcm
    }

    static func feed(_ run: inout ZeroRun, zeros seconds: Double) -> [ZeroRun.Change] {
        var changes: [ZeroRun.Change] = []
        for _ in 0..<Int((seconds / 0.02).rounded()) {
            if let change = run.add(buffer(seconds: 0.02)) { changes.append(change) }
        }
        return changes
    }

    @Test func exactZerosTurnSilentOnceAtTheWindowAndNotBefore() {
        var run = ZeroRun()
        #expect(Self.feed(&run, zeros: ZeroRun.window - 0.02).isEmpty)
        #expect(run.add(Self.buffer(seconds: 0.02)) == .silent)
        #expect(Self.feed(&run, zeros: 30).isEmpty, "said once, however long it lasts")
    }

    @Test func onceSilentItCountsNoMoreZerosHoweverLongTheyLast() {
        var run = ZeroRun()
        #expect(Self.feed(&run, zeros: ZeroRun.window) == [.silent])
        let counted = run.zeros
        #expect(Self.feed(&run, zeros: 30).isEmpty)
        #expect(run.zeros == counted, "a call track of zeros all day never overflows the count")
        #expect(run.add(Self.buffer(seconds: 0.02, value: 0.01)) == .sounding)
        #expect(run.zeros == 0)
    }

    @Test func oneSampleOfSoundIsSoundEvenFarBelowHearing() {
        var run = ZeroRun()
        #expect(run.add(Self.buffer(seconds: 0.02, value: 1e-9)) == .sounding)
        #expect(run.add(Self.buffer(seconds: 0.02, value: 0.3)) == nil)
    }

    @Test func soundAfterSilenceSaysSoAndStartsTheWindowOver() {
        var run = ZeroRun()
        #expect(Self.feed(&run, zeros: ZeroRun.window) == [.silent])
        #expect(run.add(Self.buffer(seconds: 0.02, value: 0.01)) == .sounding)
        #expect(Self.feed(&run, zeros: ZeroRun.window - 0.1).isEmpty)
        #expect(Self.feed(&run, zeros: 0.1) == [.silent])
    }

    @Test func shortPausesBetweenSoundNeverTurnSilent() {
        var run = ZeroRun()
        var changes: [ZeroRun.Change] = []
        for _ in 0..<20 {
            if let change = run.add(Self.buffer(seconds: 0.02, value: 0.2)) {
                changes.append(change)
            }
            changes += Self.feed(&run, zeros: ZeroRun.window - 0.5)
        }
        #expect(changes == [.sounding])
    }

    @Test func theWindowIsCountedInSecondsWhateverTheRate() {
        var run = ZeroRun()
        #expect(run.add(Self.buffer(seconds: ZeroRun.window - 0.01, rate: 48_000)) == nil)
        #expect(run.add(Self.buffer(seconds: 0.01, rate: 48_000)) == .silent)
    }
}
