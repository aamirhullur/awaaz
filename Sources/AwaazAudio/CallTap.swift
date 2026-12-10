import CoreAudio
import Foundation
import os

// ADR 0003 D188
/// The call track: what one app plays, every process of it, through a tap that leaves the call audible and keeps reading while awaaz mutes other audio.
public final class CallTap: TrackCapturing {
    typealias Opener = @Sendable ([AudioObjectID]) throws(CaptureError) -> any CaptureSource

    private let capture: TrackCapture<[AudioObjectID]>
    private let matches: @Sendable (AudioProcess) -> Bool
    private let ownPID: pid_t
    private let lists: @Sendable () -> AsyncStream<[AudioProcess]>

    /// A tap on the app `bundleID`, its helpers folded in as the mute exceptions fold them.
    public convenience init(app bundleID: String) {
        self.init(matching: { $0.belongs(to: bundleID) })
    }

    // ADR 0003 D222
    /// A tap on every process but Awaaz's own and the spared ones: what this Mac plays, for a meeting started with no app to name.
    public static func everyApp() -> CallTap {
        CallTap(matching: everyAppMatches)
    }

    static let everyAppMatches: @Sendable (AudioProcess) -> Bool = { !$0.isSpared }

    init(
        matching matches: @escaping @Sendable (AudioProcess) -> Bool, ownPID: pid_t = getpid(),
        lists: @escaping @Sendable () -> AsyncStream<[AudioProcess]> = CallTap.processLists,
        open: @escaping Opener = { processes throws(CaptureError) in
            try ProcessTap(processes: processes)
        }
    ) {
        self.matches = matches
        self.ownPID = ownPID
        self.lists = lists
        capture = TrackCapture("call", open: open)
    }

    /// Taps the app's processes now, or once it has some, and streams what they play until `stop`.
    @concurrent
    public func start() async throws -> AsyncStream<CapturedBuffer> {
        let target: @Sendable ([AudioProcess]) -> [AudioObjectID]? = { [matches, ownPID] list in
            Self.target(in: list, matching: matches, ownPID: ownPID)
        }
        return try await capture.start(
            watching: lists,
            begin: { feed, initial throws(CaptureError) in
                try await feed.begin(on: target(initial))
            },
            target: target)
    }

    @concurrent
    public func stop() async {
        await capture.beginStop()?.value
    }

    static func target(
        in list: [AudioProcess], matching matches: (AudioProcess) -> Bool, ownPID: pid_t
    ) -> [AudioObjectID]? {
        let tapped = list.filter { $0.pid != ownPID && matches($0) }.map(\.object).sorted()
        return tapped.isEmpty ? nil : tapped
    }

    // ADR 0003 D190
    static func processLists() -> AsyncStream<[AudioProcess]> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let queue = DispatchQueue(label: "com.razah.awaaz.audio.processes")
            let system = AudioObjectID(kAudioObjectSystemObject)
            let watched = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var address = watched
            let listener:
                @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) ->
                    Void = { _, _ in
                        continuation.yield(OtherAudioMuter.processes())
                    }
            let status = AudioObjectAddPropertyListenerBlock(system, &address, queue, listener)
            if status != noErr {
                Log.audio.error("process list listener failed: \(status)")
            }
            continuation.onTermination = { _ in
                var address = watched
                AudioObjectRemovePropertyListenerBlock(system, &address, queue, listener)
            }
            queue.async {
                continuation.yield(OtherAudioMuter.processes())
            }
        }
    }
}
