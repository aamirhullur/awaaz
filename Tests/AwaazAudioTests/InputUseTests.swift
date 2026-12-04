import AVFAudio
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

@Suite struct InputUseTests {
    static func recording(
        _ object: AudioObjectID, pid: pid_t, bundleID: String, app: String = "",
        isRecording: Bool = true
    ) -> AudioProcess {
        AudioProcess(
            object: object, pid: pid, bundleID: bundleID, app: app, isPlaying: false,
            isRecording: isRecording)
    }

    // ADR 0003 D200
    @Test func aHelperRecordingCountsAsItsApp() {
        let helper = Self.recording(
            11, pid: 110, bundleID: "com.google.Chrome.helper", app: "com.google.Chrome")
        #expect(InputUse.apps(of: [helper], ownPID: 1) == ["com.google.Chrome"])
    }

    @Test func webKitRecordingCountsAsSafari() {
        let webKit = Self.recording(12, pid: 120, bundleID: "com.apple.WebKit.GPU")
        #expect(InputUse.apps(of: [webKit], ownPID: 1) == ["com.apple.Safari"])
    }

    @Test func onlyProcessesRunningAnInputCount() {
        let zoom = Self.recording(13, pid: 130, bundleID: "us.zoom.xos", app: "us.zoom.xos")
        let music = Self.recording(
            14, pid: 140, bundleID: "com.apple.Music", app: "com.apple.Music", isRecording: false)
        #expect(InputUse.apps(of: [zoom, music], ownPID: 1) == ["us.zoom.xos"])
    }

    @Test func awaazLeavesItselfOut() {
        let awaaz = Self.recording(
            15, pid: 999, bundleID: "com.razah.awaaz", app: "com.razah.awaaz")
        #expect(InputUse.apps(of: [awaaz], ownPID: 999).isEmpty)
    }

    @Test func aProcessOutsideAnAppGoesByItsOwnIdAndOneWithNoIdIsLeftOut() {
        let tool = Self.recording(16, pid: 160, bundleID: "com.example.recorder")
        let nameless = Self.recording(17, pid: 170, bundleID: "")
        #expect(InputUse.apps(of: [tool, nameless], ownPID: 1) == ["com.example.recorder"])
    }

    @Test func theFirstReportIsWhoIsRecordingNow() async {
        let zoom = Self.recording(
            0x7FFF_0013, pid: 130, bundleID: "us.zoom.xos", app: "us.zoom.xos")
        let use = InputUse(ownPID: 1, processes: { [zoom] })
        var changes = use.changes().makeAsyncIterator()
        #expect(await changes.next() == ["us.zoom.xos"])
    }

    @Test func theFakeReportsNowThenEachChangeAndForgetsAWatcherThatLeaves() async throws {
        let fake = FakeInputUse(["us.zoom.xos"])
        let reported = Mutex<[Set<String>]>([])
        let watching = Task {
            for await apps in fake.changes() {
                let count = reported.withLock { reports in
                    reports.append(apps)
                    return reports.count
                }
                if count == 2 { break }
            }
        }
        defer { watching.cancel() }
        try #require(await eventually { reported.withLock { $0.count == 1 } })
        fake.post([])
        try #require(await eventually { reported.withLock { $0.count == 2 } })
        await watching.value
        #expect(reported.withLock { $0 } == [["us.zoom.xos"], []])
        #expect(fake.watchers == 0)
    }

    @Test func aFakeTracksBuffersCutLikeARealOne() async throws {
        let track = FakeTrack()
        let stream = try await track.start()
        await #expect(throws: CaptureError.alreadyRunning) { try await track.start() }
        var audio = Track()
        audio.silence(0.5)
        audio.tone(1.5)
        audio.silence(1)
        for (_, buffer) in audio.buffers { track.deliver(buffer) }
        await track.stop()
        var cutter = PauseCutter()
        var pieces: [PauseCutter.Piece] = []
        for await buffer in stream { pieces += cutter.add(buffer) }
        pieces += cutter.finish()
        #expect(pieces.count == 1)
        #expect(track.starts == 1 && track.stops == 1 && !track.isRunning)
    }
}
