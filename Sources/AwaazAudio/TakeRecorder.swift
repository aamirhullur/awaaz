import AVFAudio
import AudioToolbox

// ADR 0003 D178
/// Writes a take as AAC 32 kbps mono at 16 kHz, the m4a that History stores and replays.
public struct TakeRecorder {
    /// Where the m4a is being written.
    public let url: URL
    /// Frames written so far, at 16 kHz.
    public private(set) var frames = 0

    private let handle: Handle
    private let converter: FormatConverter

    /// Seconds of audio written so far.
    public var duration: TimeInterval { Double(frames) / FormatConverter.sampleRate }

    /// The bit rate the AAC encoder accepts at 16 kHz; 64 kbps is rejected on this Mac.
    public static let bitRate: UInt32 = 32_000

    /// Seconds of audio the header space at the front of the file is sized for (about 12 KB). Longer takes are still valid, their header just lands at the end.
    public static let reservedSeconds: Float64 = 120

    /// Creates the file and a converter from `sourceFormat`, the format the appended buffers arrive in.
    public init(url: URL, sourceFormat: AVAudioFormat) throws(RecordingError) {
        guard
            let client = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: FormatConverter.sampleRate, channels: 1,
                interleaved: true)
        else {
            throw .cannotCreate(url, "no 16 kHz Int16 format")
        }
        handle = try Handle(url: url, client: client)
        do {
            converter = try FormatConverter(from: sourceFormat, to: client)
        } catch {
            throw .cannotConvert(error)
        }
        self.url = url
    }

    /// Converts one buffer in the source format and appends it.
    public mutating func append(_ buffer: AVAudioPCMBuffer) throws(RecordingError) {
        let converted: AVAudioPCMBuffer
        do {
            converted = try converter.convert(buffer)
        } catch {
            throw .cannotConvert(error)
        }
        try write(converted)
    }

    /// Appends the audio of a captured buffer.
    public mutating func append(_ captured: CapturedBuffer) throws(RecordingError) {
        try append(captured.buffer)
    }

    /// Writes the frames the resampler still holds and closes the file so its header is complete. Appending afterwards throws.
    public mutating func finish() throws(RecordingError) {
        guard handle.isOpen else {
            throw .finished(url)
        }
        defer { handle.close() }
        let tail: AVAudioPCMBuffer
        do {
            tail = try converter.flush()
        } catch {
            throw .cannotConvert(error)
        }
        try write(tail)
    }

    private mutating func write(_ buffer: AVAudioPCMBuffer) throws(RecordingError) {
        guard handle.isOpen else { throw .finished(url) }
        guard buffer.frameLength > 0 else { return }
        let status = ExtAudioFileWrite(handle.file, buffer.frameLength, buffer.audioBufferList)
        guard status == noErr else {
            throw .writeFailed(url, "ExtAudioFileWrite \(status)")
        }
        frames += Int(buffer.frameLength)
    }

    // ADR 0003 D118
    private final class Handle {
        let file: ExtAudioFileRef
        private let url: URL
        private(set) var isOpen = true

        init(url: URL, client: AVAudioFormat) throws(RecordingError) {
            var fileFormat = AudioStreamBasicDescription(
                mSampleRate: FormatConverter.sampleRate, mFormatID: kAudioFormatMPEG4AAC,
                mFormatFlags: 0,
                mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: 1,
                mBitsPerChannel: 0, mReserved: 0)
            var created: ExtAudioFileRef?
            let status = ExtAudioFileCreateWithURL(
                url as CFURL, kAudioFileM4AType, &fileFormat, nil,
                AudioFileFlags.eraseFile.rawValue,
                &created)
            guard status == noErr, let created else {
                throw .cannotCreate(url, "ExtAudioFileCreateWithURL \(status)")
            }
            file = created
            self.url = url
            try configure(client: client)
        }

        deinit {
            close()
        }

        func close() {
            guard isOpen else { return }
            isOpen = false
            ExtAudioFileDispose(file)
        }

        private func configure(client: AVAudioFormat) throws(RecordingError) {
            var format = client.streamDescription.pointee
            let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try check(
                ExtAudioFileSetProperty(
                    file, kExtAudioFileProperty_ClientDataFormat, formatSize, &format),
                "client format")
            let encoder = try part(kExtAudioFileProperty_AudioConverter, "encoder")
            var bitRate = TakeRecorder.bitRate
            try check(
                AudioConverterSetProperty(
                    encoder, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size),
                    &bitRate),
                "bit rate \(bitRate)")
            // ADR 0003 D119
            var config: UnsafeRawPointer?
            let configSize = UInt32(MemoryLayout<UnsafeRawPointer?>.size)
            try check(
                ExtAudioFileSetProperty(
                    file, kExtAudioFileProperty_ConverterConfig, configSize, &config),
                "encoder config")
            let audioFile = try part(kExtAudioFileProperty_AudioFile, "audio file")
            var reserved = TakeRecorder.reservedSeconds
            try check(
                AudioFileSetProperty(
                    audioFile, kAudioFilePropertyReserveDuration,
                    UInt32(MemoryLayout<Float64>.size), &reserved),
                "header reservation")
        }

        private func part(
            _ id: ExtAudioFilePropertyID, _ step: String
        ) throws(RecordingError) -> OpaquePointer {
            var part: OpaquePointer?
            var size = UInt32(MemoryLayout<OpaquePointer?>.size)
            try check(ExtAudioFileGetProperty(file, id, &size, &part), step)
            guard let part else { throw .cannotCreate(url, "no \(step)") }
            return part
        }

        private func check(_ status: OSStatus, _ step: String) throws(RecordingError) {
            guard status == noErr else {
                throw .cannotCreate(url, "\(step) failed: \(status)")
            }
        }
    }
}
