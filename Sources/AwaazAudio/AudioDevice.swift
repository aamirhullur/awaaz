import CoreAudio

/// An input device as the CoreAudio HAL reports it.
public struct AudioDevice: Sendable, Equatable, Hashable, Identifiable {
    /// How the device is connected, from the HAL's transport type. The raw value is what a
    /// stored take keeps.
    public enum Transport: String, Sendable, Equatable, Hashable {
        case builtIn
        case usb
        case bluetooth
        /// An iPhone microphone over Continuity, wired or wireless.
        case continuity
        case virtual
        case other
    }

    /// The HAL object id, valid only until the device is unplugged.
    public let id: AudioDeviceID
    /// The persistent unique id, stable across reconnects and reboots.
    public let uid: String
    /// The name System Settings shows.
    public let name: String
    /// Whether this is the system default input right now.
    public let isDefault: Bool
    /// How the device is connected.
    public let transport: Transport

    public init(
        id: AudioDeviceID, uid: String, name: String, isDefault: Bool,
        transport: Transport = .other
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.isDefault = isDefault
        self.transport = transport
    }
}
