import CoreAudio
import Foundation
import IOKit
import os

/// Lists input devices through the CoreAudio HAL and watches them come and go, without polling.
public struct AudioDevices: Sendable {
    public init() {}

    /// Every device with at least one input stream, in HAL order.
    public static func inputs() -> [AudioDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let defaultID = defaultInput(of: system)
        return deviceIDs(of: system).compactMap { id in
            guard hasInputStreams(id),
                let uid = string(of: id, selector: kAudioDevicePropertyDeviceUID),
                let name = string(of: id, selector: kAudioObjectPropertyName)
            else { return nil }
            return AudioDevice(
                id: id, uid: uid, name: name, isDefault: id == defaultID,
                transport: transport(of: id))
        }
    }

    static func inputIDs() -> [AudioDeviceID] {
        deviceIDs(of: AudioObjectID(kAudioObjectSystemObject)).filter(hasInputStreams)
    }

    /// The first input whose uid or name appears in `priority`, else the default input, else the first input.
    public static func pick(priority: [String]) -> AudioDevice? {
        pick(priority: priority, from: inputs(), lidClosed: isLidClosed)
    }

    // ADR 0003 D160
    /// The device `pick(priority:)` would choose from `devices`, for callers that already hold the list.
    public static func pick(
        priority: [String], from devices: [AudioDevice], lidClosed: Bool = false
    ) -> AudioDevice? {
        for key in priority {
            if let match = devices.first(where: { $0.uid == key || $0.name == key }) {
                return match
            }
        }
        let fallback = devices.first(where: \.isDefault) ?? devices.first
        if fallback?.transport == .bluetooth, !lidClosed,
            let builtIn = devices.first(where: { $0.transport == .builtIn })
        {
            return builtIn
        }
        return fallback
    }

    // ADR 0003 D230
    static func next(priority: [String], without left: Set<String>) -> AudioDevice? {
        next(priority: priority, without: left, from: inputs(), lidClosed: isLidClosed)
    }

    static func next(
        priority: [String], without left: Set<String>, from devices: [AudioDevice], lidClosed: Bool
    ) -> AudioDevice? {
        let hearing = devices.filter { device in
            guard !left.contains(device.uid) else { return false }
            return switch device.transport {
            case .builtIn: !lidClosed
            case .virtual: priority.contains(device.uid) || priority.contains(device.name)
            default: true
            }
        }
        let builtInFirst =
            hearing.filter { $0.transport == .builtIn }
            + hearing.filter { $0.transport != .builtIn }
        return pick(priority: priority, from: builtInFirst, lidClosed: lidClosed)
    }

    // ADR 0003 D159
    /// The Mac's own microphone to bridge the start of a take on `device`, for a Bluetooth headset only. Nil while the lid is closed.
    public static func bridge(for device: AudioDevice?) -> AudioDevice? {
        guard device?.transport == .bluetooth else { return nil }
        return bridge(for: device, from: inputs(), lidClosed: isLidClosed)
    }

    /// The device `bridge(for:)` would choose from `devices`.
    public static func bridge(
        for device: AudioDevice?, from devices: [AudioDevice], lidClosed: Bool
    ) -> AudioDevice? {
        guard device?.transport == .bluetooth, !lidClosed else { return nil }
        return devices.first { $0.transport == .builtIn }
    }

    /// Whether a laptop's lid is shut, which disconnects its built-in microphone. False without a lid or when IOKit does not say.
    public static var isLidClosed: Bool {
        let root = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let state = IORegistryEntryCreateCFProperty(
            root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return (state?.takeRetainedValue() as? Bool) ?? false
    }

    /// The current inputs first, then a fresh list whenever a device appears, disappears or becomes the default.
    public func changes() -> AsyncStream<[AudioDevice]> {
        Self.changes(
            on: DispatchQueue(label: "com.razah.awaaz.audio.devices"),
            read: Self.inputs, observe: Self.observe)
    }

    static func changes(
        on queue: DispatchQueue, read: @escaping @Sendable () -> [AudioDevice],
        observe: (DispatchQueue, @escaping @Sendable () -> Void) -> @Sendable () -> Void
    ) -> AsyncStream<[AudioDevice]> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let publish: @Sendable () -> Void = { continuation.yield(read()) }
            let stop = observe(queue, publish)
            continuation.onTermination = { _ in stop() }
            // ADR 0003 D20
            queue.async(execute: publish)
        }
    }

    private static func observe(
        on queue: DispatchQueue, publish: @escaping @Sendable () -> Void
    ) -> @Sendable () -> Void {
        let system = AudioObjectID(kAudioObjectSystemObject)
        // ADR 0003 D20
        let listener:
            @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) ->
                Void = { _, _ in publish() }
        for selector in watchedSelectors {
            var address = Self.address(selector)
            let status = AudioObjectAddPropertyListenerBlock(system, &address, queue, listener)
            if status != noErr {
                Log.audio.error("device listener for \(selector) failed: \(status)")
            }
        }
        return {
            for selector in watchedSelectors {
                var address = Self.address(selector)
                AudioObjectRemovePropertyListenerBlock(system, &address, queue, listener)
            }
        }
    }

    private static let watchedSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
    ]

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func dataSize(
        of object: AudioObjectID, _ address: inout AudioObjectPropertyAddress
    ) -> UInt32? {
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else {
            return nil
        }
        return size
    }

    private static func deviceIDs(of system: AudioObjectID) -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        guard var size = dataSize(of: system, &address), size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        return ids
    }

    private static func defaultInput(of system: AudioObjectID) -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id) == noErr, id != 0
        else {
            return nil
        }
        return id
    }

    static func isRunningSomewhere(_ device: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
            && value != 0
    }

    static func transport(of device: AudioDeviceID) -> AudioDevice.Transport {
        var address = address(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return .other
        }
        return transport(value)
    }

    static func transport(_ type: UInt32) -> AudioDevice.Transport {
        switch type {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeContinuityCaptureWired,
            kAudioDeviceTransportTypeContinuityCaptureWireless:
            .continuity
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate,
            kAudioDeviceTransportTypeAutoAggregate:
            .virtual
        default: .other
        }
    }

    private static func hasInputStreams(_ device: AudioDeviceID) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        guard let size = dataSize(of: device, &address) else { return false }
        return size >= UInt32(MemoryLayout<AudioStreamID>.size)
    }

    private static func string(
        of object: AudioObjectID, selector: AudioObjectPropertySelector
    ) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
            let value
        else {
            return nil
        }
        // ADR 0003 D21
        return value.takeRetainedValue() as String
    }
}
