import CoreAudio
import Testing

@testable import AwaazAudio

// ADR 0003 D216
@Suite(.timeLimit(.minutes(1))) struct SystemAudioGrantTests {
    typealias Heard = SystemAudioGrant.Heard

    final class Played {
        var times = 0
        var stopped = false
    }

    final class Current {
        var output: SystemAudioGrant.Output

        init(_ output: SystemAudioGrant.Output) {
            self.output = output
        }
    }

    static let speakers = AudioObjectID(41)
    static let headset = AudioObjectID(42)

    static func format(bits: UInt32, float: Bool) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger,
            mBytesPerPacket: bits / 8, mFramesPerPacket: 1, mBytesPerFrame: bits / 8,
            mChannelsPerFrame: 1, mBitsPerChannel: bits, mReserved: 0)
    }

    static func output(
        on device: AudioObjectID = speakers, bits: UInt32, float: Bool
    ) -> SystemAudioGrant.Output {
        SystemAudioGrant.Output(device: device, format: format(bits: bits, float: float))
    }

    static let step = 0.02

    static func reads(_ seconds: Double) -> Int { Int((seconds / step).rounded()) }

    static func quiet(_ seconds: Double) -> [Heard] {
        Array(repeating: .read(sounds: false, seconds: step, rendered: 0), count: reads(seconds))
    }

    static func tone(_ seconds: Double, after played: Double = 0) -> [Heard] {
        (1...reads(seconds)).map {
            .read(sounds: false, seconds: step, rendered: played + Double($0) * step)
        }
    }

    static func stalled(_ seconds: Double, at played: Double) -> [Heard] {
        Array(
            repeating: .read(sounds: false, seconds: step, rendered: played), count: reads(seconds))
    }

    static func parts(
        _ script: [Heard],
        output: SystemAudioGrant.Output = SystemAudioGrant.Output(
            device: speakers, format: format(bits: 32, float: true)),
        onceTapped: SystemAudioGrant.Output? = nil, running: Bool = true,
        played: Played = Played()
    ) -> SystemAudioGrant.Parts {
        let current = Current(output)
        return SystemAudioGrant.Parts(
            output: { current.output },
            play: { _, _ in
                played.times += 1
                return SystemAudioGrant.Playing(
                    stop: { played.stopped = true }, running: { running })
            },
            tap: { heard, _ in
                if let onceTapped { current.output = onceTapped }
                for event in script { heard.yield(event) }
                return {}
            })
    }

    final class OutputWithASlowTap {
        let toneRenderedWhileTheTapIsMade: Double
        let startUpZeros: Double
        var tone: SystemAudioGrant.Rendered?
        var tap: (heard: AsyncStream<Heard>.Continuation, stamp: @Sendable () -> Double)?

        init(toneRenderedWhileTheTapIsMade: Double, startUpZeros: Double) {
            self.toneRenderedWhileTheTapIsMade = toneRenderedWhileTheTapIsMade
            self.startUpZeros = startUpZeros
        }

        var parts: SystemAudioGrant.Parts {
            SystemAudioGrant.Parts(
                output: { SystemAudioGrantTests.output(bits: 32, float: true) },
                play: { _, rendered in
                    self.tone = rendered
                    self.heardOnceBothRun()
                    return SystemAudioGrant.Playing(stop: {}, running: { true })
                },
                tap: { heard, stamp in
                    self.tone?.add(
                        UInt32(self.toneRenderedWhileTheTapIsMade * SystemAudioGrant.rate))
                    self.tap = (heard, stamp)
                    for _ in 0..<SystemAudioGrantTests.reads(self.startUpZeros) {
                        heard.yield(
                            .read(
                                sounds: false, seconds: SystemAudioGrantTests.step,
                                rendered: stamp()))
                    }
                    self.heardOnceBothRun()
                    return {}
                })
        }

        func heardOnceBothRun() {
            guard let tap, tone != nil else { return }
            tap.heard.yield(
                .read(sounds: true, seconds: SystemAudioGrantTests.step, rendered: tap.stamp()))
        }
    }

    @Test func zerosOnceTheToneHasRenderedMeanDenied() async {
        let played = Played()
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.quiet(1) + Self.tone(SystemAudioGrant.listen), played: played))
        #expect(answer == false)
        #expect(played.times == 1)
        #expect(played.stopped)
    }

    @Test func aSlowTapsStartUpZerosAreNeverReadAsDenied() async {
        let output = OutputWithASlowTap(
            toneRenderedWhileTheTapIsMade: SystemAudioGrant.listen,
            startUpZeros: SystemAudioGrant.listen)
        let answer = await SystemAudioGrant.check(with: output.parts)
        #expect(
            answer == true,
            "a tone played before the tap would render half a second while the tap starts, and its start-up zeros would read as denied"
        )
    }

    @Test func noToneIsPlayedUntilTheTapReads() async {
        let played = Played()
        let answer = await SystemAudioGrant.check(with: Self.parts([.ended], played: played))
        #expect(answer == nil)
        #expect(played.times == 0, "a tap that ends before it reads leaves no tone playing")
    }

    @Test func anySoundMeansAllowed() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(Self.tone(0.2) + [.read(sounds: true, seconds: 0.02, rendered: 0.22)]))
        #expect(answer == true)
    }

    @Test func anOutputThatStartsLateIsNeverReadAsDenied() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(Self.quiet(SystemAudioGrant.giveUp) + Self.tone(1)))
        #expect(answer == nil, "zeros before the tone plays say nothing about the grant")
    }

    @Test func aToneThatRendersOnceThenStallsIsNeverReadAsDenied() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.tone(Self.step) + Self.stalled(SystemAudioGrant.giveUp, at: Self.step)))
        #expect(answer == nil, "zeros read while no tone plays say nothing about the grant")
    }

    @Test func anOutputThatChangesMidCheckIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.tone(0.2) + [.outputChanged]
                    + Self.tone(SystemAudioGrant.listen, after: 0.2)))
        #expect(answer == nil)
    }

    @Test func anOutputThatStoppedIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.tone(SystemAudioGrant.listen), running: false))
        #expect(answer == nil)
    }

    @Test func aTapThatEndsIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(Self.tone(0.2) + [.ended] + Self.tone(1, after: 0.2)))
        #expect(answer == nil)
    }

    // ADR 0003 D217
    @Test func anOutputOfSixteenBitsOrFewerIsUnknownWithoutPlaying() async {
        let played = Played()
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.tone(1), output: Self.output(bits: 16, float: false),
                played: played))
        #expect(answer == nil)
        #expect(played.times == 0, "no tone played that the output may round to zero")
    }

    // ADR 0003 D217
    @Test func anOutputThatDropsToSixteenBitsOnceTappedIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.quiet(1) + Self.tone(SystemAudioGrant.listen),
                onceTapped: Self.output(bits: 16, float: false)))
        #expect(
            answer == nil,
            "a headset that turns to call mode on the same device may round the tone to zero, and no listener says so"
        )
    }

    // ADR 0003 D217
    @Test func anOutputOnAnotherDeviceOnceTappedIsUnknown() async {
        let answer = await SystemAudioGrant.check(
            with: Self.parts(
                Self.quiet(1) + Self.tone(SystemAudioGrant.listen),
                onceTapped: Self.output(on: Self.headset, bits: 32, float: true)))
        #expect(answer == nil, "zeros heard on one output say nothing about another")
    }

    @Test func onlyIntegerOutputsOfSixteenBitsOrFewerMayDropTheTone() {
        #expect(SystemAudioGrant.carriesTone(Self.format(bits: 32, float: true)))
        #expect(SystemAudioGrant.carriesTone(Self.format(bits: 24, float: false)))
        #expect(!SystemAudioGrant.carriesTone(Self.format(bits: 16, float: false)))
        #expect(!SystemAudioGrant.carriesTone(Self.format(bits: 8, float: false)))
    }
}
