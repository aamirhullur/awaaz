import AVFAudio
import CoreAudio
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
}
