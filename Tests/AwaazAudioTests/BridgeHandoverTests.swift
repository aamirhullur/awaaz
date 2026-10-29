import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct BridgeHandoverTests {
    private static let rate: Double = 48_000

    /// A buffer starting at `start` ms of host time, silent (exact zeros) for its first
    /// `silentMS`, a sine of `amplitude` after that.
    private func buffer(
        at start: Double, milliseconds: Double = 100, silentMS: Double = 0,
        amplitude: Float = 0.3, rate: Double = rate
    ) throws -> CapturedBuffer {
        let frames = AVAudioFrameCount(rate * milliseconds / 1000)
        let pcm = try #require(
            Sine.buffer(sampleRate: rate, frames: frames, amplitudes: [amplitude]))
        let silent = min(Int(rate * silentMS / 1000), Int(frames))
        if let data = pcm.floatChannelData?[0] {
            for frame in 0..<silent { data[frame] = 0 }
        }
        let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: 10 + start / 1000))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    private func milliseconds(_ sent: [(CapturedBuffer, BridgeHandover.Source)]) -> Double {
        sent.reduce(0) {
            $0 + Double($1.0.buffer.frameLength) / $1.0.buffer.format.sampleRate * 1000
        }
    }

    /// Where each sent buffer starts, in ms of the test's host time.
    private func starts(_ sent: [(CapturedBuffer, BridgeHandover.Source)]) -> [Double] {
        sent.map { ((AVAudioTime.seconds(forHostTime: $0.0.time.hostTime) - 10) * 1000).rounded() }
    }

    @Test func theHeadsetsZerosAreDroppedWhileTheBridgeCarriesTheTake() throws {
        var handover = BridgeHandover()
        let bridged = handover.receive(try buffer(at: 0), from: .bridge)
        let zeros = handover.receive(try buffer(at: 0, silentMS: 100), from: .headset)
        #expect(bridged.send.count == 1)
        #expect(bridged.send.first?.1 == .bridge)
        #expect(zeros.send.isEmpty)
        #expect(!zeros.endsBridge)
        #expect(!handover.isLive)
    }

    /// What AirPods send entering their call profile: a faint burst, exact zeros to 560 ms,
    /// then the microphone. The burst runs about 300 ms itself (260 to 360 over 84 takes,
    /// 2026-10-08) and is not the headset's audio: the bridge carries the take through it and
    /// the zeros, so none of them reach the take.
    @Test func theCallProfilesBurstBeforeItsZerosDoesNotEndTheBridge() throws {
        var handover = BridgeHandover()
        var sent: [(CapturedBuffer, BridgeHandover.Source)] = []
        for index in 0..<14 {
            let start = Double(index) * 100
            sent += handover.receive(try buffer(at: start), from: .bridge).send
            let headset =
                switch index {
                case 0...2: try buffer(at: start, amplitude: 0.00005)
                case 3...4: try buffer(at: start, silentMS: 100)
                case 5: try buffer(at: start, silentMS: 60)
                default: try buffer(at: start)
                }
            sent += handover.receive(headset, from: .headset).send
            // The bridge is still the take while the burst and the zeros last.
            #expect(handover.isLive == (index >= 10))
        }
        #expect(abs(milliseconds(sent) - 1400) < 0.1)
        #expect(abs(handover.bridgedSeconds - 1.1) < 0.0001)
        // The bridge reached 1100 ms when the headset had been real for long enough.
        #expect(starts(sent.filter { $0.1 == .headset }) == [1100, 1200, 1300])
    }

    /// A run of zeros shorter than a millisecond is a quiet moment, not the profile's zeros.
    @Test func aBriefRunOfZerosKeepsTheHeadsetsAudioReal() throws {
        var handover = BridgeHandover()
        let speaking = try buffer(at: 0, milliseconds: 600)
        if let data = speaking.buffer.floatChannelData?[0] {
            for frame in 4800..<4830 { data[frame] = 0 }
        }
        let outcome = handover.receive(speaking, from: .headset)
        #expect(outcome.endsBridge)
        #expect(abs(milliseconds(outcome.send) - 600) < 0.1)
    }

    @Test func theHandoverWaitsForTheBridgeToReachTheHeadsetsRealAudio() throws {
        var handover = BridgeHandover()
        var sent: [(CapturedBuffer, BridgeHandover.Source)] = []
        sent += handover.receive(try buffer(at: 0), from: .bridge).send
        // The headset is real from 120 ms; by 680 ms it has been for long enough, while the
        // bridge has sent only up to 100.
        for (start, silent) in [(80.0, 40.0), (180, 0), (280, 0), (380, 0), (480, 0), (580, 0)] {
            #expect(
                handover.receive(try buffer(at: start, silentMS: silent), from: .headset)
                    .send.isEmpty)
        }
        let reaches = handover.receive(try buffer(at: 100), from: .bridge)
        #expect(reaches.endsBridge)
        sent += reaches.send
        #expect(handover.isLive)
        #expect(handover.receive(try buffer(at: 200), from: .bridge).send.isEmpty)
        sent += handover.receive(try buffer(at: 680), from: .headset).send
        // 0 to 120 from the bridge, 120 to 780 from the headset: nothing twice, nothing lost.
        #expect(abs(milliseconds(sent) - 780) < 0.1)
        #expect(sent.map(\.1) == [.bridge, .bridge] + Array(repeating: .headset, count: 7))
        #expect(abs(handover.bridgedSeconds - 0.12) < 0.0001)
    }

    /// The bridge ran past the start of the headset's real audio, over several of its
    /// buffers: all of them are dropped, and the headset resumes exactly where it ended.
    @Test func aBridgeAlreadyPastTheRealAudioIsNotHeardTwice() throws {
        var handover = BridgeHandover()
        var sent: [(CapturedBuffer, BridgeHandover.Source)] = []
        for start in stride(from: 0.0, through: 300, by: 100) {
            sent += handover.receive(try buffer(at: start), from: .bridge).send
        }
        // The bridge reached 400 ms; the headset is real from 110 and delivers late.
        let speaks = handover.receive(try buffer(at: 70, silentMS: 40), from: .headset)
        sent += speaks.send
        for start in [170.0, 270, 370, 470] {
            sent += handover.receive(try buffer(at: start), from: .headset).send
        }
        let real = handover.receive(try buffer(at: 570), from: .headset)
        #expect(real.endsBridge)
        sent += real.send
        sent += handover.receive(try buffer(at: 670), from: .headset).send
        #expect(abs(milliseconds(sent) - 770) < 0.1)
        #expect(starts(sent.filter { $0.1 == .headset }) == [400, 470, 570, 670])
    }

    @Test func aStalledBridgeReleasesTheHeldAudio() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        // Real from 140 ms, long enough by 700, while the bridge stopped at 100.
        _ = handover.receive(try buffer(at: 100, silentMS: 40), from: .headset)
        for start in [200.0, 300, 400, 500, 600] {
            _ = handover.receive(try buffer(at: start), from: .headset)
        }
        for start in [700.0, 800] {
            #expect(!handover.receive(try buffer(at: start), from: .headset).endsBridge)
        }
        // Held to 1000 ms, past the cutoff plus the settle and the stall.
        let outcome = handover.receive(try buffer(at: 900), from: .headset)
        #expect(outcome.endsBridge)
        #expect(outcome.send.count == 9)
        #expect(handover.isLive)
    }

    /// A take released while the cutover waits keeps the headset's audio it was holding.
    @Test func theEndOfATakeSendsWhatTheCutoverHeld() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        for (start, silent) in [(50.0, 80.0), (150, 0), (250, 0), (350, 0), (450, 0), (550, 0)] {
            _ = handover.receive(try buffer(at: start, silentMS: silent), from: .headset)
        }
        let held = handover.finish()
        #expect(held.count == 6)
        #expect(held.allSatisfy { $0.1 == .headset })
        #expect(abs(milliseconds(held) - 520) < 0.1)
        #expect(handover.finish().isEmpty)
    }

    /// Ended before the headset's audio was real: the bridge carried all of it.
    @Test func aTakeThatEndsBeforeTheHeadsetIsRealIsTheBridges() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        _ = handover.receive(try buffer(at: 0, silentMS: 40), from: .headset)
        #expect(handover.finish().isEmpty)
        #expect(!handover.isLive)
    }

    @Test func theBridgeNeverDeliveringLeavesTheHeadsetFromItsRealAudio() throws {
        var handover = BridgeHandover()
        #expect(!handover.receive(try buffer(at: 0, silentMS: 40), from: .headset).endsBridge)
        for start in [100.0, 200, 300, 400] {
            #expect(!handover.receive(try buffer(at: start), from: .headset).endsBridge)
        }
        let real = handover.receive(try buffer(at: 500), from: .headset)
        #expect(real.endsBridge)
        #expect(abs(milliseconds(real.send) - 560) < 0.1)
    }

    @Test func aBufferWithoutHostTimeHandsTheTakeToTheHeadsetAsItIs() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3]))
        let untimed = CapturedBuffer(
            buffer: pcm, time: AVAudioTime(sampleTime: 0, atRate: 48_000),
            level: AudioLevel(measuring: pcm))
        let outcome = handover.receive(untimed, from: .headset)
        #expect(outcome.endsBridge)
        #expect(outcome.send.count == 1)
    }

    @Test func slicingCopiesTheRightFrames() throws {
        let pcm = try #require(Sine.buffer(sampleRate: 16_000, frames: 1600, amplitudes: [0.3]))
        let part = try #require(pcm.slice(from: 400, frames: 800))
        #expect(part.frameLength == 800)
        let source = try #require(pcm.floatChannelData?[0])
        let copied = try #require(part.floatChannelData?[0])
        #expect(copied[0] == source[400])
        #expect(copied[799] == source[1199])
        #expect(pcm.slice(from: 1000, frames: 800) == nil)
    }
}
