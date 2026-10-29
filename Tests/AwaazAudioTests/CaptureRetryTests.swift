import AVFoundation
import Testing

@testable import AwaazAudio

@Suite struct CaptureRetryTests {
    static let continuity = AudioDevice(
        id: 7, uid: "continuity", name: "iPhone Microphone", isDefault: false)
    static let builtIn = AudioDevice(
        id: 1, uid: "builtin", name: "MacBook Pro Microphone", isDefault: true)

    struct Unrelated: Error {}

    @Test(
        "a pinned device that is gone or will not start falls back to the default",
        arguments: [
            CaptureError.deviceGone(continuity),
            .engineFailed("Error Domain=com.apple.coreaudio.avfaudio Code=-10868"),
        ])
    func pinnedRefusalFallsBack(error: CaptureError) {
        #expect(CaptureRetry.fallsBackToDefault(after: error, pinned: true))
    }

    @Test(
        "the default input never falls back to itself",
        arguments: [
            CaptureError.deviceGone(builtIn),
            .engineFailed("no input device"),
        ])
    func defaultDoesNotFallBack(error: CaptureError) {
        #expect(!CaptureRetry.fallsBackToDefault(after: error, pinned: false))
    }

    @Test(
        "a missing grant, a running capture or a configuration change never retries",
        arguments: [
            CaptureError.microphoneNotAuthorized(.denied),
            .alreadyRunning,
            .configurationChanged,
        ])
    func otherFailuresDoNotRetry(error: CaptureError) {
        #expect(!CaptureRetry.fallsBackToDefault(after: error, pinned: true))
        #expect(!CaptureRetry.fallsBackToDefault(after: error, pinned: false))
    }

    @Test("an error from outside capture never retries")
    func foreignErrorDoesNotRetry() {
        #expect(!CaptureRetry.fallsBackToDefault(after: Unrelated(), pinned: true))
        #expect(!CaptureRetry.fallsBackToDefault(after: CancellationError(), pinned: true))
    }

    @Test("only a device other than the default is pinned")
    func pinnedDevices() {
        #expect(CaptureRetry.isPinned(Self.continuity))
        #expect(!CaptureRetry.isPinned(Self.builtIn))
        #expect(!CaptureRetry.isPinned(nil))
    }
}
