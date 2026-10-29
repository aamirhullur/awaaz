import AVFAudio
import AudioToolbox

/// Writes a take as AAC 32 kbps mono at 16 kHz, the m4a that History stores and replays.
///
/// Built on ExtAudioFile rather than AVAudioFile because only the former exposes the header reservation: the default reserves 24 KB per file, which is three times the audio of a short take.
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
        guard handle.isOpen else {
            throw .finished(url)
        }
        guard buffer.frameLength > 0 else { return }
        let status = ExtAudioFileWrite(handle.file, buffer.frameLength, buffer.audioBufferList)
        guard status == noErr else {
            throw .writeFailed(url, "ExtAudioFileWrite \(status)")
        }
        frames += Int(buffer.frameLength)
    }

    /// Owns the ExtAudioFile so it is disposed exactly once, on `close` or when the recorder goes away.
    private final class Handle {
        let file: ExtAudioFileRef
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
            do {
                try configure(client: client)
            } catch {
                ExtAudioFileDispose(file)
                throw .cannotCreate(url, error.description)
            }
        }

        deinit {
            close()
        }

        func close() {
            guard isOpen else { return }
            isOpen = false
            ExtAudioFileDispose(file)
        }

        private func configure(client: AVAudioFormat) throws(Failure) {
            var clientFormat = client.streamDescription.pointee
            try check(
                ExtAudioFileSetProperty(
                    file, kExtAudioFileProperty_ClientDataFormat,
                    UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &clientFormat),
                "client format")
            var converter: AudioConverterRef?
            var converterSize = UInt32(MemoryLayout<AudioConverterRef?>.size)
            try check(
                ExtAudioFileGetProperty(
                    file, kExtAudioFileProperty_AudioConverter, &converterSize, &converter),
                "encoder")
            guard let converter else { throw .missing("encoder") }
            var bitRate = TakeRecorder.bitRate
            try check(
                AudioConverterSetProperty(
                    converter, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size),
                    &bitRate),
                "bit rate \(bitRate)")
            // Tells the file its encoder settings changed; the value is a null CFArrayRef.
            var config: UnsafeRawPointer?
            try check(
                ExtAudioFileSetProperty(
                    file, kExtAudioFileProperty_ConverterConfig,
                    UInt32(MemoryLayout<UnsafeRawPointer?>.size),
                    &config),
                "encoder config")
            var audioFile: AudioFileID?
            var audioFileSize = UInt32(MemoryLayout<AudioFileID?>.size)
            try check(
                ExtAudioFileGetProperty(
                    file, kExtAudioFileProperty_AudioFile, &audioFileSize, &audioFile),
                "audio file")
            guard let audioFile else { throw .missing("audio file") }
            var reserved = TakeRecorder.reservedSeconds
            try check(
                AudioFileSetProperty(
                    audioFile, kAudioFilePropertyReserveDuration,
                    UInt32(MemoryLayout<Float64>.size),
                    &reserved),
                "header reservation")
        }

        private func check(_ status: OSStatus, _ step: String) throws(Failure) {
            guard status == noErr else { throw .step(step, status) }
        }

        enum Failure: Error, CustomStringConvertible {
            case step(String, OSStatus)
            case missing(String)

            var description: String {
                switch self {
                case .step(let step, let status): "\(step) failed: \(status)"
                case .missing(let what): "no \(what)"
                }
            }
        }
    }
}
