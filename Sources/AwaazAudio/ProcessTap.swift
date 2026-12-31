import CoreAudio
import Foundation
import Synchronization

struct TapDevice: Sendable {
    let tap: AudioObjectID
    let device: AudioObjectID

    init(_ description: CATapDescription, named name: String) throws(CaptureError) {
        description.uuid = UUID()
        description.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else {
            throw .engineFailed("\(name) tap not made (\(status))")
        }
        var device = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(
            Self.aggregate(of: description, named: name), &device)
        guard status == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            throw .engineFailed("\(name) tap's device not made (\(status))")
        }
        self.tap = tap
        self.device = device
    }

    static func aggregate(of description: CATapDescription, named name: String) -> CFDictionary {
        let prefix = name.lowercased().replacing(" ", with: "-")
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceUIDKey: "\(prefix)-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        return settings as CFDictionary
    }

    func destroy() {
        AudioHardwareDestroyAggregateDevice(device)
        AudioHardwareDestroyProcessTap(tap)
    }
}

// ADR 0003 D186
final class ProcessTap: CaptureSource {
    private let tapped: TapDevice
    private let input: DeviceInput
    private let released = Atomic<Bool>(false)

    init(processes: [AudioObjectID]) throws(CaptureError) {
        let description = CATapDescription(monoMixdownOfProcesses: processes)
        // ADR 0003 D187
        description.muteBehavior = .unmuted
        let tapped = try TapDevice(description, named: "Awaaz Call")
        do throws(CaptureError) {
            // ADR 0003 D233
            input = try DeviceInput(
                device: tapped.device, splitOnHostClockBreak: true, checksStart: false)
        } catch {
            tapped.destroy()
            throw error
        }
        self.tapped = tapped
    }

    deinit {
        stop()
    }

    var format: AudioStreamBasicDescription? {
        AudioProperty.value(
            kAudioTapPropertyFormat, of: tapped.tap, initial: AudioStreamBasicDescription())
    }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        try input.start(into: sink, ended: ended)
    }

    func stop() {
        input.stop()
        guard !released.exchange(true, ordering: .acquiringAndReleasing) else { return }
        tapped.destroy()
    }
}
