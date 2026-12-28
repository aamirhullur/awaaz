import CoreAudio
import Foundation
import Synchronization

// ADR 0003 D186
final class ProcessTap: CaptureSource {
    private let tap: AudioObjectID
    private let device: AudioObjectID
    private let input: DeviceInput
    private let released = Atomic<Bool>(false)

    init(processes: [AudioObjectID]) throws(CaptureError) {
        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.isPrivate = true
        // ADR 0003 D187
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else {
            throw .engineFailed("call tap not made (\(status))")
        }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Awaaz Call",
            kAudioAggregateDeviceUIDKey: "awaaz-call-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard status == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            throw .engineFailed("call tap's device not made (\(status))")
        }
        do throws(CaptureError) {
            // ADR 0003 D233
            input = try DeviceInput(
                device: device, splitOnHostClockBreak: true, checksStart: false)
        } catch {
            AudioHardwareDestroyAggregateDevice(device)
            AudioHardwareDestroyProcessTap(tap)
            throw error
        }
        self.tap = tap
        self.device = device
    }

    deinit {
        stop()
    }

    var format: AudioStreamBasicDescription? {
        AudioProperty.value(
            kAudioTapPropertyFormat, of: tap, initial: AudioStreamBasicDescription())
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
        AudioHardwareDestroyAggregateDevice(device)
        AudioHardwareDestroyProcessTap(tap)
    }
}
