import AwaazAudio

/// The microphones as Settings lists them: the ranked ones in order, connected or not, then the
/// connected ones not yet ranked, with the one the next take would use.
struct MicrophoneList: Equatable {
    /// One row: a device in the priority list, connected or not, or a connected one outside it.
    struct Entry: Identifiable, Equatable {
        let uid: String
        let name: String
        /// How it is connected; nil while it is not.
        let transport: AudioDevice.Transport?
        let isRanked: Bool
        var id: String { uid }
        var isConnected: Bool { transport != nil }
    }

    /// The connected inputs, as AwaazAudio reports them.
    let devices: [AudioDevice]
    /// Microphone uids in order of preference, from Settings.
    let priority: [String]

    /// The ranked devices in order, connected or not, then the connected ones not yet ranked.
    var entries: [Entry] {
        let ranked = priority.map { uid in
            let device = devices.first { $0.uid == uid }
            return Entry(
                uid: uid, name: device?.name ?? uid, transport: device?.transport, isRanked: true)
        }
        let rest = devices.filter { !priority.contains($0.uid) }.map { device in
            Entry(uid: device.uid, name: device.name, transport: device.transport, isRanked: false)
        }
        return ranked + rest
    }

    /// The device the next take would use, by the rule the capture uses.
    var current: AudioDevice? {
        AudioDevices.pick(priority: priority, from: devices)
    }

    /// The priority list a switch-off seeds: the devices as they are now, the default first.
    var seededPriority: [String] {
        (devices.filter(\.isDefault) + devices.filter { !$0.isDefault }).map(\.uid)
    }

    /// Every entry's uid in row order, for reordering the whole list at once.
    var orderedUIDs: [String] {
        entries.map(\.uid)
    }

    /// The line under a device's name: its kind, whether it is in use, and for an iPhone what
    /// happens when it will not start.
    static func subtitle(for entry: Entry, inUse: Bool) -> String {
        guard let transport = entry.transport else { return "Not connected." }
        if transport == .continuity {
            return inUse
                ? "Continuity, in use. Skipped when it refuses to start."
                : "Continuity. Skipped when it refuses to start."
        }
        let kind =
            switch transport {
            case .builtIn: "Built-in"
            case .usb: "USB"
            case .bluetooth: "Bluetooth"
            case .virtual: "Virtual"
            case .continuity, .other: "External"
            }
        return inUse ? "\(kind), in use." : "\(kind)."
    }
}
