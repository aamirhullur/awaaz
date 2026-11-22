import AwaazAudio

struct MicrophoneList: Equatable {
    struct Entry: Identifiable, Equatable {
        let uid: String
        let name: String
        let transport: AudioDevice.Transport?
        let isRanked: Bool
        var id: String { uid }
        var isConnected: Bool { transport != nil }
    }

    let devices: [AudioDevice]
    let priority: [String]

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

    var current: AudioDevice? {
        AudioDevices.pick(priority: priority, from: devices)
    }

    var seededPriority: [String] {
        (devices.filter(\.isDefault) + devices.filter { !$0.isDefault }).map(\.uid)
    }

    var orderedUIDs: [String] {
        entries.map(\.uid)
    }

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
