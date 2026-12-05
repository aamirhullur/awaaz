import CoreAudio
import Testing

@testable import AwaazAudio

// ADR 0003 D213
@Suite(.timeLimit(.minutes(1))) struct SystemAudioGrantTests {
    typealias Heard = SystemAudioGrant.Heard

    final class Played {
        var times = 0
        var stopped = false
    }

    static func format(bits: UInt32, float: Bool) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger,
            mBytesPerPacket: bits / 8, mFramesPerPacket: 1, mBytesPerFrame: bits / 8,
            mChannelsPerFrame: 1, mBitsPerChannel: bits, mReserved: 0)
    }

    static func zeros(_ seconds: Double) -> [Heard] {
        Array(
            repeating: .read(sounds: false, seconds: 0.02), count: Int((seconds / 0.02).rounded()))
    }

    static func parts(
        _ script: [Heard], output: AudioStreamBasicDescription = format(bits: 32, float: true),
        running: Bool = true, played: Played = Played()
    ) -> SystemAudioGrant.Parts {
        SystemAudioGrant.Parts(
            output: { output },
            play: { _ in
                played.times += 1
                return SystemAudioGrant.Playing(
                    stop: { played.stopped = true }, running: { running })
            },
            tap: { heard in
                for event in script { heard.yield(event) }
                return {}
            })
    }

    @Test func zerosOnceTheToneHasRenderedMeanDenied() async {
        let played = Played()
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.zeros(1) + [.rendered] + Self.zeros(SystemAudioGrant.listen), played: played))
        #expect(answer == false)
        #expect(played.stopped)
    }

    @Test func anySoundMeansAllowed() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts([.rendered] + Self.zeros(0.2) + [.read(sounds: true, seconds: 0.02)]))
        #expect(answer == true)
    }

    @Test func anOutputThatStartsLateIsNeverReadAsDenied() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(Self.zeros(SystemAudioGrant.giveUp) + [.rendered] + Self.zeros(1)))
        #expect(answer == nil, "zeros before the tone plays say nothing about the grant")
    }

    @Test func anOutputThatChangesMidCheckIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                [.rendered] + Self.zeros(0.2) + [.outputChanged]
                    + Self.zeros(SystemAudioGrant.listen)))
        #expect(answer == nil)
    }

    @Test func anOutputThatStoppedIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                [.rendered] + Self.zeros(SystemAudioGrant.listen), running: false))
        #expect(answer == nil)
    }

    @Test func aTapThatEndsIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts([.rendered] + Self.zeros(0.2) + [.ended] + Self.zeros(1)))
        #expect(answer == nil)
    }

    // ADR 0003 D214
    @Test func anOutputOfSixteenBitsOrFewerIsUnknownWithoutPlaying() async {
        let played = Played()
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                [.rendered] + Self.zeros(1), output: Self.format(bits: 16, float: false),
                played: played))
        #expect(answer == nil)
        #expect(played.times == 0, "no tone played that the output may round to zero")
    }

    @Test func onlyIntegerOutputsOfSixteenBitsOrFewerMayDropTheTone() {
        #expect(SystemAudioGrant.carriesTone(Self.format(bits: 32, float: true)))
        #expect(SystemAudioGrant.carriesTone(Self.format(bits: 24, float: false)))
        #expect(!SystemAudioGrant.carriesTone(Self.format(bits: 16, float: false)))
        #expect(!SystemAudioGrant.carriesTone(Self.format(bits: 8, float: false)))
    }
}
