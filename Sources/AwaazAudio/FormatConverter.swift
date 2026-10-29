import AVFAudio

/// Resamples buffers to 16 kHz mono, keeping the resampler's state between calls so consecutive buffers join seamlessly.
///
/// Wraps one stateful `AVAudioConverter`, so use one converter per stream rather than sharing a copy between two.
public struct FormatConverter {
    /// The sample rate every converted buffer has.
    public static let sampleRate: Double = 16_000

    /// The format buffers arrive in.
    public let source: AVAudioFormat
    /// The format buffers leave in.
    public let target: AVAudioFormat

    private let converter: AVAudioConverter

    /// A converter to 16 kHz mono in `commonFormat`: Float32 for recognition, Int16 for the recorder.
    public init(
        from source: AVAudioFormat, commonFormat: AVAudioCommonFormat = .pcmFormatFloat32
    )
        throws(ConversionError)
    {
        guard commonFormat == .pcmFormatFloat32 || commonFormat == .pcmFormatInt16,
            let target = AVAudioFormat(
                commonFormat: commonFormat, sampleRate: Self.sampleRate, channels: 1,
                interleaved: false)
        else {
            throw .unsupportedSampleFormat(commonFormat)
        }
        try self.init(from: source, to: target)
    }

    /// A converter between two explicit formats, for when the target is dictated by a file.
    public init(from source: AVAudioFormat, to target: AVAudioFormat) throws(ConversionError) {
        guard let converter = AVAudioConverter(from: source, to: target) else {
            throw .noConverter(from: source, to: target)
        }
        self.source = source
        self.target = target
        self.converter = converter
    }

    /// Converts one buffer. The resampler works in blocks, so each call can return somewhat fewer or more frames than the exact ratio; `flush` returns the remainder at the end.
    public func convert(_ buffer: AVAudioPCMBuffer) throws(ConversionError) -> AVAudioPCMBuffer {
        let ratio = target.sampleRate / source.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw .allocationFailed
        }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            guard !supplied else {
                // Nothing more this round; the converter keeps its state for the next buffer.
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        if status == .error {
            throw .conversionFailed(error.map { String(describing: $0) } ?? "unknown")
        }
        return output
    }

    /// Drains the frames the resampler is still holding and resets it, so the next `convert` starts a fresh stream.
    public func flush() throws(ConversionError) -> AVAudioPCMBuffer {
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 4096) else {
            throw .allocationFailed
        }
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            outStatus.pointee = .endOfStream
            return nil
        }
        converter.reset()
        if status == .error {
            throw .conversionFailed(error.map { String(describing: $0) } ?? "unknown")
        }
        return output
    }
}
