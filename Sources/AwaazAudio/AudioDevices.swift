import CoreAudio
import Foundation
import IOKit
import os

/// Lists input devices through the CoreAudio HAL and watches them come and go, without polling.
public struct AudioDevices: Sendable {
    public init() {}

    /// Every device with at least one input stream, in HAL order.
    public static func inputs() -> [AudioDevice] {
        let defaultID = AudioProperty.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        return inputIDs().compactMap { id in
            guard let uid = AudioProperty.string(kAudioDevicePropertyDeviceUID, of: id),
                let name = AudioProperty.string(kAudioObjectPropertyName, of: id)
            else { return nil }
            let type = AudioProperty.number(kAudioDevicePropertyTransportType, of: id)
            return AudioDevice(
                id: id, uid: uid, name: name, isDefault: id == defaultID,
                transport: transport(type ?? kAudioDeviceTransportTypeUnknown))
        }
    }

    static func inputIDs() -> [AudioDeviceID] {
        AudioProperty.objects(kAudioHardwarePropertyDevices, of: AudioProperty.system).filter {
            !AudioProperty.objects(
                kAudioDevicePropertyStreams, of: $0, scope: kAudioObjectPropertyScopeInput
            ).isEmpty
        }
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
        let named = priority.lazy.compactMap { key in
            devices.first { $0.uid == key || $0.name == key }
        }
        if let first = named.first { return first }
        let fallback = devices.first(where: \.isDefault) ?? devices.first
        return bridge(for: fallback, from: devices, lidClosed: lidClosed) ?? fallback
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
        // ADR 0003 D20
        let listener: AudioProperty.Listener = { _, _ in publish() }
        for selector in watchedSelectors {
            let status = AudioProperty.listen(
                to: AudioProperty.address(selector), of: AudioProperty.system, on: queue, listener)
            if status != noErr {
                Log.audio.error("device listener for \(selector) failed: \(status)")
            }
        }
        return {
            for selector in watchedSelectors {
                AudioProperty.unlisten(
                    to: AudioProperty.address(selector), of: AudioProperty.system, on: queue,
                    listener)
            }
        }
    }

    private static let watchedSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
    ]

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
}
