import AVFAudio
import AwaazTestSupport
import Synchronization
import Testing

@testable import AwaazAudio

final class EventLog: Sendable {
    private let entries = Mutex<[String]>([])

    var all: [String] { entries.withLock { $0 } }

    func add(_ entry: String) {
        entries.withLock { $0.append(entry) }
    }
}

final class HeldTeardown: Sendable {
    private let entered = Atomic(false)
    private let gate = DispatchSemaphore(value: 0)

    var isHeld: Bool { entered.load(ordering: .acquiring) }

    func hold() {
        entered.store(true, ordering: .releasing)
        guard !onSwiftPool else {
            Issue.record("a held teardown would hold a thread of the Swift pool")
            return
        }
        gate.wait()
    }

    func release() { gate.signal() }
}

final class HandOffSource: CaptureSource {
    private struct State {
        var sink: (@Sendable (CapturedBuffer) -> Void)?
        var ended: (@Sendable (DeviceInput.Ending) -> Void)?
        var starts = 0
        var stops = 0
        var lastWords: (@Sendable () -> Void)?
    }

    let name: String
    private let state = Mutex(State())
    private let log: EventLog?
    private let fails: Bool

    init(_ name: String, log: EventLog? = nil, fails: Bool = false) {
        self.name = name
        self.log = log
        self.fails = fails
    }

    var starts: Int { state.withLock { $0.starts } }
    var stops: Int { state.withLock { $0.stops } }
    var isRunning: Bool { state.withLock { $0.sink != nil } }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        if fails { throw .engineFailed("\(name) refused") }
        state.withLock {
            $0.sink = sink
            $0.ended = ended
            $0.starts += 1
        }
        log?.add("start \(name)")
    }

    func stop() {
        let lastWords = state.withLock { state -> (@Sendable () -> Void)? in
            guard state.sink != nil else { return nil }
            defer { state.lastWords = nil }
            return state.lastWords
        }
        lastWords?()
        state.withLock {
            if $0.sink != nil { $0.stops += 1 }
            $0.sink = nil
        }
        log?.add("stop \(name)")
    }

    func onStop(_ lastWords: @escaping @Sendable () -> Void) {
        state.withLock { $0.lastWords = lastWords }
    }

    func deliver(_ buffer: CapturedBuffer) {
        state.withLock { $0.sink }?(buffer)
    }

    func end(_ ending: DeviceInput.Ending) {
        state.withLock { $0.ended }?(ending)
    }
}

final class OpenedSources: Sendable {
    private let made = Mutex<[String: [HandOffSource]]>([:])
    private let refused = Mutex<Set<String>>([])
    let log = EventLog()

    func open(_ name: String) throws(CaptureError) -> any CaptureSource {
        let fails = refused.withLock { $0.contains(name) }
        let source = HandOffSource(name, log: log, fails: fails)
        made.withLock { $0[name, default: []].append(source) }
        return source
    }

    func refuse(_ name: String) {
        refused.withLock { _ = $0.insert(name) }
    }

    func opened(_ name: String) -> [HandOffSource] {
        made.withLock { $0[name] ?? [] }
    }

    func latest(_ name: String) -> HandOffSource? {
        opened(name).last
    }

    var count: Int { made.withLock { $0.values.reduce(0) { $0 + $1.count } } }
}

final class SourceReports<Report: Sendable>: Sendable {
    private struct State {
        var latest: Report
        var subscriber: AsyncStream<Report>.Continuation?
    }

    private let state: Mutex<State>

    init(_ initial: Report) {
        state = Mutex(State(latest: initial))
    }

    func changes() -> AsyncStream<Report> {
        let (stream, continuation) = AsyncStream<Report>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        state.withLock { state in
            state.subscriber = continuation
            continuation.yield(state.latest)
        }
        return stream
    }

    func change(to report: Report) {
        state.withLock { state in
            state.latest = report
            state.subscriber?.yield(report)
        }
    }
}

func buffers(from start: Double, to end: Double, marked mark: Float = 0) -> [CapturedBuffer] {
    var buffers: [CapturedBuffer] = []
    var at = start
    while at < end - 1e-9 {
        let frames = AVAudioFrameCount(min(320, ((end - at) * 16_000).rounded()))
        guard let pcm = AVAudioPCMBuffer(pcmFormat: CaptureStream.format, frameCapacity: frames),
            let data = pcm.floatChannelData?[0]
        else { break }
        pcm.frameLength = frames
        for frame in 0..<Int(frames) {
            data[frame] = Float(at) + mark
        }
        buffers.append(
            CapturedBuffer(
                buffer: pcm, time: AVAudioTime(hostTime: Track.hostTime(at)),
                level: AudioLevel(measuring: pcm)))
        at += Double(frames) / 16_000
    }
    return buffers
}

func gather(_ stream: AsyncStream<CapturedBuffer>) async -> [CapturedBuffer] {
    var gathered: [CapturedBuffer] = []
    for await buffer in stream {
        gathered.append(buffer)
    }
    return gathered
}

func expectStartDuringTeardownRefused(
    _ track: some TrackCapturing, sources: OpenedSources, name: String
) async throws {
    let stream = try await track.start()
    let source = try #require(sources.latest(name))
    let teardown = HeldTeardown()
    defer { teardown.release() }
    source.onStop(teardown.hold)
    let stopping = Task { await track.stop() }
    try #require(await eventually { teardown.isHeld })
    await #expect(throws: CaptureError.alreadyRunning) { try await track.start() }
    #expect(sources.opened(name).count == 1)
    teardown.release()
    await stopping.value
    _ = await gather(stream)
    await track.stop()
    let restarted = try await track.start()
    await track.stop()
    _ = await gather(restarted)
}

@Suite struct SourceSwitchTests {
    private func feed(
        _ sources: OpenedSources
    ) -> (SourceSwitch<String>, AsyncStream<CapturedBuffer>) {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let output = CaptureStream(into: continuation, meetingTrack: true)
        let feed = SourceSwitch<String>("test", into: output) {
            name throws(CaptureError) in try sources.open(name)
        }
        return (feed, stream)
    }

    private func seconds(_ buffers: [CapturedBuffer]) -> Double {
        buffers.reduce(0) { $0 + Double($1.buffer.frameLength) / 16_000 }
    }

    // ADR 0003 D184
    @Test func aNewSourceTakesOverWithNoGapAndNoOverlap() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        old.onStop {
            for buffer in buffers(from: 1, to: 1.1) { old.deliver(buffer) }
        }
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        let new = try #require(sources.latest("new"))
        #expect(old.stops == 0, "the old source runs until the new one is heard")
        for buffer in buffers(from: 0.9, to: 1.3, marked: 100) { new.deliver(buffer) }
        try #require(await eventually { old.stops == 1 })
        for buffer in buffers(from: 1.3, to: 1.5, marked: 100) { new.deliver(buffer) }
        await feed.end()
        let out = await gather(stream)
        #expect(abs(seconds(out) - 1.5) < 0.001, "every moment once")
        for (earlier, later) in zip(out, out.dropFirst()) {
            let step = Track.seconds(later.time.hostTime) - Track.seconds(earlier.time.hostTime)
            #expect(abs(step - Double(earlier.buffer.frameLength) / 16_000) < 0.0005)
        }
        for buffer in out {
            let fromNew = (buffer.buffer.floatChannelData?[0][0] ?? 0) >= 100
            #expect(
                fromNew == (Track.seconds(buffer.time.hostTime) >= 1.1 - 1e-6),
                "the old source's audio up to its last, the new one's from there")
        }
    }

    @Test func theOldSourceRunsUntilItReachesTheNewOnesFirstBuffer() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 1.2, to: 1.4, marked: 100) { new.deliver(buffer) }
        #expect(old.stops == 0, "a new source that started late waits for the old one")
        for buffer in buffers(from: 1, to: 1.2) { old.deliver(buffer) }
        try #require(await eventually { old.stops == 1 })
        await feed.end()
        let out = await gather(stream)
        #expect(abs(seconds(out) - 1.4) < 0.001, "nothing lost while the new source started")
        for (earlier, later) in zip(out, out.dropFirst()) {
            let step = Track.seconds(later.time.hostTime) - Track.seconds(earlier.time.hostTime)
            #expect(abs(step - Double(earlier.buffer.frameLength) / 16_000) < 0.0005)
        }
    }

    // ADR 0003 D205
    @Test func aStalledSourceGivesWayOnceTheNewOneHoldsHalfASecond() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 1.5, to: 1.98, marked: 100) { new.deliver(buffer) }
        #expect(old.stops == 0)
        for buffer in buffers(from: 1.98, to: 2, marked: 100) { new.deliver(buffer) }
        try #require(await eventually { old.stops == 1 })
        await feed.end()
        #expect(abs(seconds(await gather(stream)) - 1.5) < 0.001, "the held half second kept")
    }

    @Test func aLiveSourceThatGoesAwayHandsOverToTheNextAtOnce() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        old.end(.gone)
        try #require(await eventually { old.stops == 1 })
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 0, to: 0.1) { new.deliver(buffer) }
        await feed.end()
        #expect(await gather(stream).count == 5)
        #expect(sources.opened("old").count == 1, "the old one is not opened again")
    }

    @Test func aNextSourceThatChangesRateBeforeTakingOverOpensAgain() async throws {
        let sources = OpenedSources()
        let (feed, _) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        feed.follow("headset")
        try #require(await eventually { sources.latest("headset")?.isRunning == true })
        try #require(sources.latest("headset")).end(.formatChanged)
        try #require(await eventually { sources.opened("headset").count == 2 })
        try #require(await eventually { sources.latest("headset")?.isRunning == true })
        #expect(sources.opened("headset").first?.stops == 1)
        #expect(old.stops == 0, "the old source runs on while the next one opens again")
        await feed.end()
    }

    @Test func followingTheSameTargetOpensNothing() async throws {
        let sources = OpenedSources()
        let (feed, _) = feed(sources)
        try await feed.begin(on: "mic")
        feed.follow("mic")
        feed.follow("other")
        try #require(await eventually { sources.latest("other")?.isRunning == true })
        #expect(sources.opened("mic").count == 1)
        await feed.end()
    }

    @Test func returningToTheLiveTargetDropsOnlyThePendingSource() async throws {
        let sources = OpenedSources()
        let (feed, _) = feed(sources)
        try await feed.begin(on: "mic")
        feed.follow("headset")
        try #require(await eventually { sources.latest("headset")?.isRunning == true })
        feed.follow("mic")
        feed.follow("usb")
        try #require(await eventually { sources.latest("usb")?.isRunning == true })
        #expect(sources.opened("mic").count == 1)
        #expect(sources.latest("mic")?.isRunning == true)
        #expect(sources.latest("headset")?.stops == 1)
        await feed.end()
    }

    @Test func aSourceThatWillNotOpenLeavesTheOldOneRunning() async throws {
        let sources = OpenedSources()
        sources.refuse("broken")
        let (feed, _) = feed(sources)
        try await feed.begin(on: "mic")
        feed.follow("broken")
        feed.follow("mic")
        feed.follow("usb")
        try #require(await eventually { sources.latest("usb")?.isRunning == true })
        let mic = try #require(sources.latest("mic"))
        for buffer in buffers(from: 0, to: 0.1) { mic.deliver(buffer) }
        for buffer in buffers(from: 0, to: 0.1) {
            try #require(sources.latest("usb")).deliver(buffer)
        }
        try #require(await eventually { mic.stops == 1 }, "stopped only for usb")
        #expect(sources.opened("mic").count == 1, "still on the mic after the failure")
        await feed.end()
    }

    @Test func aFirstSourceThatWillNotOpenFailsTheStart() async {
        let sources = OpenedSources()
        sources.refuse("broken")
        let (feed, _) = feed(sources)
        await #expect(throws: CaptureError.engineFailed("broken refused")) {
            try await feed.begin(on: "broken")
        }
        await feed.end()
    }

    // ADR 0003 D185
    @Test func aSourceThatChangedRateIsStoppedBeforeItOpensAgain() async throws {
        let sources = OpenedSources()
        let (feed, _) = feed(sources)
        try await feed.begin(on: "headset")
        try #require(sources.latest("headset")).end(.formatChanged)
        try #require(await eventually { sources.opened("headset").count == 2 })
        try #require(await eventually { sources.latest("headset")?.isRunning == true })
        #expect(
            sources.log.all == ["start headset", "stop headset", "start headset"])
        await feed.end()
    }

    @Test func followingNothingClosesTheSourceAndKeepsTheStream() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "app")
        feed.follow(nil)
        feed.follow("app")
        try #require(await eventually { sources.opened("app").count == 2 })
        let reopened = try #require(sources.opened("app").last)
        try #require(await eventually { reopened.isRunning })
        #expect(sources.opened("app").first?.stops == 1)
        for buffer in buffers(from: 0, to: 0.1) { reopened.deliver(buffer) }
        await feed.end()
        #expect(await gather(stream).count == 5)
    }

    @Test func endingLetsTheLastBuffersOutFirst() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "mic")
        let mic = try #require(sources.latest("mic"))
        mic.onStop {
            for buffer in buffers(from: 0, to: 0.2) { mic.deliver(buffer) }
        }
        await feed.end()
        #expect(abs(seconds(await gather(stream)) - 0.2) < 0.001)
        feed.follow("other")
        await feed.end()
        #expect(sources.latest("other") == nil, "nothing opens once ended")
    }

    @Test func losingAllTargetsDrainsAudioAlreadyHeldForHandover() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        try await feed.begin(on: "new")
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 1.1, to: 1.3, marked: 100) { new.deliver(buffer) }

        try await feed.begin(on: nil)
        await feed.end()

        let out = await gather(stream)
        let fromNew = out.filter { ($0.buffer.floatChannelData?[0][0] ?? 0) >= 100 }
        #expect(abs(seconds(fromNew) - 0.2) < 0.001)
    }

    @Test func anIncomingSourceThatEndsDrainsItsHeldAudioBeforeReopening() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        try await feed.begin(on: "new")
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 1.1, to: 1.3, marked: 100) { new.deliver(buffer) }

        new.end(.formatChanged)
        try #require(await eventually { sources.opened("new").count == 2 })
        for buffer in buffers(from: 1, to: 1.15) { old.deliver(buffer) }
        await feed.end()

        let out = await gather(stream)
        #expect(abs(seconds(out) - 1.3) < 0.001)
        let fromNew = out.filter { ($0.buffer.floatChannelData?[0][0] ?? 0) >= 100 }
        #expect(abs(seconds(fromNew) - 0.15) < 0.001)
    }

    @Test func anUnstampedIncomingBufferDoesNotDisplaceTheLiveSource() async throws {
        let sources = OpenedSources()
        let (feed, _) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        try await feed.begin(on: "new")
        let new = try #require(sources.latest("new"))
        let buffer = try #require(buffers(from: 0, to: 0.02).first)
        new.deliver(
            CapturedBuffer(
                buffer: buffer.buffer, time: AVAudioTime(sampleTime: 0, atRate: 16_000),
                level: buffer.level))

        try await feed.begin(on: "new")

        #expect(old.isRunning)
        await feed.end()
    }

    @Test func endingSplicesBothSourcesLastBuffers() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        let new = try #require(sources.latest("new"))
        for buffer in buffers(from: 1.1, to: 1.3, marked: 100) { new.deliver(buffer) }
        old.onStop {
            for buffer in buffers(from: 1, to: 1.2) { old.deliver(buffer) }
        }
        new.onStop {
            for buffer in buffers(from: 1.3, to: 1.4, marked: 100) { new.deliver(buffer) }
        }

        await feed.end()

        let out = await gather(stream)
        #expect(abs(seconds(out) - 1.4) < 0.001)
        let fromNew = out.filter { ($0.buffer.floatChannelData?[0][0] ?? 0) >= 100 }
        #expect(abs(seconds(fromNew) - 0.2) < 0.001, "only the old source's overlap is dropped")
        #expect(sources.log.all == ["start old", "start new", "stop old", "stop new"])
    }

    @Test func aSlowTeardownKeepsOnlyTheNewestHeldAudio() async throws {
        let sources = OpenedSources()
        let (feed, stream) = feed(sources)
        try await feed.begin(on: "old")
        let old = try #require(sources.latest("old"))
        for buffer in buffers(from: 0, to: 1) { old.deliver(buffer) }
        feed.follow("new")
        try #require(await eventually { sources.latest("new")?.isRunning == true })
        let new = try #require(sources.latest("new"))
        let teardown = HeldTeardown()
        defer { teardown.release() }
        old.onStop(teardown.hold)
        for buffer in buffers(from: 1, to: 1.1, marked: 100) { new.deliver(buffer) }
        try #require(await eventually { teardown.isHeld })
        for buffer in buffers(from: 1.1, to: 3, marked: 100) { new.deliver(buffer) }
        teardown.release()

        await feed.end()

        let fromNew = await gather(stream).filter {
            ($0.buffer.floatChannelData?[0][0] ?? 0) >= 100
        }
        #expect(abs(seconds(fromNew) - 0.5) < 0.001)
        let first = try #require(fromNew.first)
        #expect(abs(Track.seconds(first.time.hostTime) - 2.5) < 0.001)
    }
}
