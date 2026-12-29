/// What a stopped take ran on: the microphone it opened, and how much of a Bluetooth take's start the Mac's microphone carried.
public struct CaptureSummary: Sendable, Equatable {
    /// The device the take opened: the one asked for, or the default input it fell to.
    public let device: AudioDevice
    /// The audio the bridge carried; nil when no bridge ran, zero when one ran but the headset delivered first.
    public let bridged: Duration?
    // ADR 0003 D235
    /// Whether no microphone heard a stretch of the take, up to its release or to where it ended by itself, long enough for a word.
    public let missedWords: Bool

    public init(device: AudioDevice, bridged: Duration? = nil, missedWords: Bool = false) {
        self.device = device
        self.bridged = bridged
        self.missedWords = missedWords
    }
}
