import AVFoundation
import CoreAudio
import os

// ADR 0003 D191
/// The You track: the person's microphone for a whole call, read beside dictation's own reader and moved to the microphone dictation would pick as devices come and go.
public final class TrackMicrophone: TrackCapturing {
    typealias Opener = @Sendable (AudioDeviceID) throws(CaptureError) -> any CaptureSource

    private let capture: TrackCapture<AudioDeviceID>
    private let priority: [String]
    private let devices: @Sendable () -> AsyncStream<[AudioDevice]>
    private let lidClosed: @Sendable () -> Bool
    private let authorization: @Sendable () -> AVAuthorizationStatus

    /// A track on the first input in `priority` by uid or name, else the one `AudioDevices.pick(priority:)` falls to.
    public convenience init(priority: [String] = []) {
        self.init(
            priority: priority, devices: { AudioDevices().changes() },
            lidClosed: { AudioDevices.isLidClosed },
            authorization: { AVCaptureDevice.authorizationStatus(for: .audio) },
            open: { id throws(CaptureError) in
                try DeviceInput(device: id, splitOnHostClockBreak: true)
            })
    }

    init(
        priority: [String], devices: @escaping @Sendable () -> AsyncStream<[AudioDevice]>,
        lidClosed: @escaping @Sendable () -> Bool,
        authorization: @escaping @Sendable () -> AVAuthorizationStatus,
        open: @escaping Opener
    ) {
        self.priority = priority
        self.devices = devices
        self.lidClosed = lidClosed
        self.authorization = authorization
        capture = TrackCapture("you", open: open)
    }

    /// Checks the microphone grant without prompting, opens the microphone and streams it until `stop`.
    @concurrent
    public func start() async throws -> AsyncStream<CapturedBuffer> {
        let status = authorization()
        guard status == .authorized else { throw CaptureError.microphoneNotAuthorized(status) }
        // ADR 0003 D192
        let pick: @Sendable ([AudioDevice]) -> AudioDevice? = { [priority, lidClosed] list in
            AudioDevices.pick(priority: priority, from: list, lidClosed: lidClosed())
        }
        return try await capture.start(
            watching: devices,
            begin: { feed, initial throws(CaptureError) in
                guard let device = pick(initial) else {
                    throw .engineFailed("no input device")
                }
                try await feed.begin(on: device.id)
                Log.audio.notice(
                    "you track on transport=\(String(describing: device.transport), privacy: .public)"
                )
            },
            target: { pick($0)?.id })
    }

    @concurrent
    public func stop() async {
        await capture.beginStop()?.value
    }
}
