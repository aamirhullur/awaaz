import AVFAudio

/// Why a `FormatConverter` could not be built or could not convert a buffer.
public enum ConversionError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Only Float32 and Int16 targets are supported.
    case unsupportedSampleFormat(AVAudioCommonFormat)
    /// CoreAudio has no path between the two formats.
    case noConverter(from: AVAudioFormat, to: AVAudioFormat)
    /// The output buffer could not be allocated.
    case allocationFailed
    /// The converter reported an error mid stream.
    case conversionFailed(String)

    public var description: String {
        switch self {
        case .unsupportedSampleFormat(let format):
            "unsupported sample format \(format.rawValue)"
        case .noConverter(let from, let to):
            "no converter from \(from) to \(to)"
        case .allocationFailed:
            "could not allocate the conversion buffer"
        case .conversionFailed(let reason):
            "conversion failed: \(reason)"
        }
    }
}
