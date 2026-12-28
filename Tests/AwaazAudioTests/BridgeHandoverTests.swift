import AVFAudio
import Testing

@testable import AwaazAudio

@Suite struct BridgeHandoverTests {
    private static let rate: Double = 48_000

    // ADR 0003 D120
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

    // ADR 0003 D121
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
            #expect(handover.isLive == (index >= 10))
        }
        #expect(abs(milliseconds(sent) - 1400) < 0.1)
        #expect(abs(handover.bridgedSeconds - 1.1) < 0.0001)
        #expect(starts(sent.filter { $0.1 == .headset }) == [1100, 1200, 1300])
    }

    // ADR 0003 D122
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
        #expect(abs(milliseconds(sent) - 780) < 0.1)
        #expect(sent.map(\.1) == [.bridge, .bridge] + Array(repeating: .headset, count: 7))
        #expect(abs(handover.bridgedSeconds - 0.12) < 0.0001)
    }

    // ADR 0003 D123
    @Test func aBridgeAlreadyPastTheRealAudioIsNotHeardTwice() throws {
        var handover = BridgeHandover()
        var sent: [(CapturedBuffer, BridgeHandover.Source)] = []
        for start in stride(from: 0.0, through: 300, by: 100) {
            sent += handover.receive(try buffer(at: start), from: .bridge).send
        }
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
        _ = handover.receive(try buffer(at: 100, silentMS: 40), from: .headset)
        for start in [200.0, 300, 400, 500, 600] {
            _ = handover.receive(try buffer(at: start), from: .headset)
        }
        for start in [700.0, 800] {
            #expect(!handover.receive(try buffer(at: start), from: .headset).endsBridge)
        }
        let outcome = handover.receive(try buffer(at: 900), from: .headset)
        #expect(outcome.endsBridge)
        #expect(outcome.send.count == 9)
        #expect(handover.isLive)
    }

    // ADR 0003 D124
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

    // ADR 0003 D125
    @Test func aTakeThatEndsBeforeTheHeadsetIsRealIsTheBridges() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        _ = handover.receive(try buffer(at: 0, silentMS: 40), from: .headset)
        #expect(handover.finish().isEmpty)
        #expect(!handover.isLive)
    }

    // ADR 0003 D228
    @Test func aBridgeLostBeforeTheCutoverSendsWhatItHeld() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        for (start, silent) in [(50.0, 80.0), (150, 0), (250, 0), (350, 0), (450, 0), (550, 0)] {
            _ = handover.receive(try buffer(at: start, silentMS: silent), from: .headset)
        }
        let held = handover.lose(.bridge)
        #expect(abs(milliseconds(held) - 520) < 0.1)
        #expect(handover.isLive)
        #expect(handover.receive(try buffer(at: 650), from: .headset).send.count == 1)
    }

    // ADR 0003 D228
    @Test func aBridgeLostBeforeTheHeadsetIsKnownToBeRealSendsItsAudioAnyway() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        _ = handover.receive(try buffer(at: 0, silentMS: 40), from: .headset)
        _ = handover.receive(try buffer(at: 100), from: .headset)
        let held = handover.lose(.bridge)
        #expect(starts(held) == [100])
        #expect(abs(milliseconds(held) - 100) < 0.1)
        #expect(handover.isLive)
    }

    // ADR 0003 D228
    @Test func aHeadsetLostBeforeTheCutoverLeavesTheBridgeCarrying() throws {
        var handover = BridgeHandover()
        _ = handover.receive(try buffer(at: 0), from: .bridge)
        for (start, silent) in [(50.0, 80.0), (150, 0), (250, 0), (350, 0), (450, 0), (550, 0)] {
            _ = handover.receive(try buffer(at: start, silentMS: silent), from: .headset)
        }
        #expect(handover.lose(.headset).isEmpty)
        #expect(!handover.isLive)
        let bridged = [100.0, 200, 300]
        for start in bridged {
            let outcome = handover.receive(try buffer(at: start), from: .bridge)
            #expect(starts(outcome.send) == [start])
            #expect(!outcome.endsBridge)
        }
        #expect(handover.finish().isEmpty)
    }

    // ADR 0003 D228
    @Test func aLossAfterTheHandoverSendsNothing() throws {
        var handover = BridgeHandover()
        for start in [0.0, 100, 200, 300, 400, 500] {
            _ = handover.receive(try buffer(at: start), from: .headset)
        }
        #expect(handover.isLive)
        #expect(handover.lose(.bridge).isEmpty)
        #expect(handover.lose(.headset).isEmpty)
        #expect(handover.isLive)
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
