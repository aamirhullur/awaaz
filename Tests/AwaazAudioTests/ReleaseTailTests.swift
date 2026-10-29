import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct ReleaseTailTests {
    private let release: UInt64 = AVAudioTime.hostTime(forSeconds: 100)

    /// `milliseconds` after the release, in host time.
    private func at(_ milliseconds: Double) -> UInt64 {
        release + AVAudioTime.hostTime(forSeconds: milliseconds / 1000)
    }

    private let tail = ReleaseTail(
        minimum: .milliseconds(80), quiet: .milliseconds(100), maximum: .milliseconds(300))

    @Test func aFixedTailEndsAtItsLengthWhateverItHears() {
        let fixed = ReleaseTail.fixed(.milliseconds(450))
        #expect(!fixed.isComplete(release: release, through: at(440), lastVoice: 0))
        #expect(fixed.isComplete(release: release, through: at(450), lastVoice: at(450)))
    }

    @Test func aVoiceThatStoppedBeforeTheReleaseWaitsOnlyTheMinimum() {
        let voice = release - AVAudioTime.hostTime(forSeconds: 0.5)
        #expect(!tail.isComplete(release: release, through: at(60), lastVoice: voice))
        #expect(tail.isComplete(release: release, through: at(80), lastVoice: voice))
    }

    @Test func aVoiceStillGoingAtTheReleaseIsHeardOutAndThenQuiet() {
        #expect(!tail.isComplete(release: release, through: at(120), lastVoice: at(120)))
        #expect(!tail.isComplete(release: release, through: at(200), lastVoice: at(120)))
        #expect(tail.isComplete(release: release, through: at(220), lastVoice: at(120)))
    }

    @Test func aVoiceSettledBeforeTheReleaseNeedsNoTail() {
        let settling = ReleaseTail(
            minimum: .milliseconds(80), quiet: .milliseconds(100), maximum: .milliseconds(300),
            settled: .milliseconds(300))
        let longQuiet = release - AVAudioTime.hostTime(forSeconds: 0.3)
        // Not before the audio reaches the release: a voice may still be in what is to come.
        let before = release - AVAudioTime.hostTime(forSeconds: 0.02)
        #expect(!settling.isComplete(release: release, through: before, lastVoice: longQuiet))
        #expect(settling.isComplete(release: release, through: at(0), lastVoice: longQuiet))
        // A voice heard closer to the release than that keeps the minimum.
        let justQuiet = release - AVAudioTime.hostTime(forSeconds: 0.25)
        #expect(!settling.isComplete(release: release, through: at(60), lastVoice: justQuiet))
        #expect(settling.isComplete(release: release, through: at(80), lastVoice: justQuiet))
        // A take with no voice in it has nothing to hear out.
        #expect(settling.isComplete(release: release, through: at(0), lastVoice: 0))
    }

    @Test func aVoiceThatNeverStopsEndsAtTheMaximum() {
        #expect(!tail.isComplete(release: release, through: at(290), lastVoice: at(290)))
        #expect(tail.isComplete(release: release, through: at(300), lastVoice: at(300)))
    }

    @Test func theFloorIsAssumedUntilAFifthOfASecondIsHeard() {
        var noise = NoiseFloor()
        for _ in 0..<(NoiseFloor.measuredAfter - 1) { noise.add(-70) }
        #expect(noise.floor == NoiseFloor.assumed)
        noise.add(-70)
        #expect(noise.floor == -70)
    }

    @Test func theFloorIsWhatAFifthOfTheTakeIsUnderAndIgnoresAWakingMicrophone() {
        var noise = NoiseFloor()
        for _ in 0..<50 { noise.add(-100) }
        for _ in 0..<20 { noise.add(-47.5) }
        for _ in 0..<80 { noise.add(-30) }
        #expect(noise.floor == -48)
        #expect(noise.voiceThreshold == -40)
    }

    @Test func theVoiceThresholdStaysInItsRange() {
        var silent = NoiseFloor()
        for _ in 0..<20 { silent.add(-85) }
        #expect(silent.voiceThreshold == NoiseFloor.voiceRange.lowerBound)
        var loud = NoiseFloor()
        for _ in 0..<20 { loud.add(-25) }
        #expect(loud.voiceThreshold == NoiseFloor.voiceRange.upperBound)
    }
}
