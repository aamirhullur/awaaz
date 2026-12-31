import AVFAudio
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

@Suite struct DeviceInputTests {
    private func stream(channels: UInt32, bits: UInt32 = 32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: channels * 4, mFramesPerPacket: 1, mBytesPerFrame: channels * 4,
            mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0)
    }

    @Test(arguments: [(1, 1), (2, 2), (4, 2), (18, 2)])
    func aDeviceWithManyInputsIsHeardOnItsFirstTwo(inputs: Int, heard: Int) throws {
        let format = try #require(DeviceInput.format(for: stream(channels: UInt32(inputs))))
        #expect(format.channelCount == AVAudioChannelCount(heard))
        #expect(format.sampleRate == 48_000)
        var assembler = ChunkAssembler(format: format)
        let samples = (0..<960 * inputs).map { Float($0 % inputs + 1) }
        let chunks = samples.withUnsafeBufferPointer {
            assembler.append(
                $0.baseAddress!, frames: 960, channels: inputs, sampleTime: 0, hostTime: nil)
        }
        let sound = try #require(chunks.first?.buffer.floatChannelData)
        for channel in 0..<heard {
            #expect(sound[channel][0] == Float(channel + 1))
            #expect(sound[channel][959] == Float(channel + 1))
        }
        #expect(throws: Never.self) { try FormatConverter(from: format) }
    }

    @Test func aDeviceWithNoInputOrAnotherSampleSizeIsRefused() {
        #expect(DeviceInput.format(for: stream(channels: 0)) == nil)
        #expect(DeviceInput.format(for: stream(channels: 2, bits: 16)) == nil)
    }

    // ADR 0003 D233
    @Test func aDeviceThatIsGoneWhenItsWatchBeginsIsToldOnce() async {
        let endings = Mutex<[DeviceInput.Ending]>([])
        let watcher = Watcher(
            device: AudioDeviceID(kAudioObjectUnknown), rate: 48_000,
            opened: Watcher.Condition(isAlive: true, rate: 48_000)
        ) { ending in endings.withLock { $0.append(ending) } }
        #expect(await eventually { !endings.withLock { $0.isEmpty } })
        watcher.cancel()
        #expect(endings.withLock { $0 } == [.gone])
    }

    // ADR 0003 D233
    @Test func onlyAChangeSinceTheOpeningEndsAnInput() {
        typealias Condition = Watcher.Condition
        let opened = Condition(isAlive: true, rate: 48_000)
        #expect(opened.ending(since: opened) == nil)
        #expect(Condition(isAlive: false, rate: nil).ending(since: opened) == .gone)
        #expect(Condition(isAlive: true, rate: 24_000).ending(since: opened) == .formatChanged)
        #expect(Condition(isAlive: true, rate: nil).ending(since: opened) == nil)
        let odd = Condition(isAlive: false, rate: 44_100)
        #expect(odd.ending(since: odd) == nil)
    }

    // ADR 0003 D232
    @Test func theAudioHeldBySmallPiecesIsSentBeforeTheEnd() async throws {
        let ring = CycleRing(channels: 1, maximumFrames: 2048)
        let format = try #require(DeviceInput.format(for: stream(channels: 1)))
        let heard = Mutex<[AVAudioFrameCount]>([])
        let consumer = Consumer(
            ring: ring, assembler: ChunkAssembler(format: format), latency: 0
        ) { captured in heard.withLock { $0.append(captured.buffer.frameLength) } }
        write(1_000, at: 0, to: ring)
        consumer.flush()
        #expect(await eventually { heard.withLock { $0 } == [960, 40] })
        write(100, at: 1_000, to: ring)
        consumer.finish()
        #expect(heard.withLock { $0 } == [960, 40, 100])
    }

    private func write(_ frames: Int, at start: Int, to ring: CycleRing) {
        var samples = [Float](repeating: 0.5, count: frames)
        samples.withUnsafeMutableBufferPointer { pointer in
            var list = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(pointer.count * MemoryLayout<Float>.size),
                    mData: pointer.baseAddress))
            var time = AudioTimeStamp()
            time.mSampleTime = Float64(start)
            time.mFlags = .sampleTimeValid
            ring.write(&list, at: time)
        }
    }
}
