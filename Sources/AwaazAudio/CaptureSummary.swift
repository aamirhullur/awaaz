/// What a stopped take ran on: the microphone it opened, and for a Bluetooth take how much of
/// its start the Mac's own microphone carried before the headset took over.
public struct CaptureSummary: Sendable, Equatable {
    /// The device the take opened: the one asked for, or the default input it fell to.
    public let device: AudioDevice
    /// The audio the bridge carried; nil when no bridge ran, zero when one ran but the headset
    /// delivered first.
    public let bridged: Duration?

    public init(device: AudioDevice, bridged: Duration? = nil) {
        self.device = device
        self.bridged = bridged
    }
}
