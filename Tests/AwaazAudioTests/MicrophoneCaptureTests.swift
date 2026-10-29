import AVFoundation
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

/// A scripted microphone: the test delivers its buffers, can hold its start, and can make it
/// end on its own as a device that leaves or changes rate does.
final class ScriptedSource: CaptureSource {
    private struct State {
        var sink: (@Sendable (CapturedBuffer) -> Void)?
        var ended: (@Sendable (DeviceInput.Ending) -> Void)?
        var starts = 0
        var stops = 0
    }

    private let state = Mutex(State())
    private let gate: DispatchSemaphore?
    private let fails: Bool

    /// `holdsStart` keeps `start` waiting until `releaseStart`; `fails` makes it throw.
    init(holdsStart: Bool = false, fails: Bool = false) {
        gate = holdsStart ? DispatchSemaphore(value: 0) : nil
        self.fails = fails
    }

    var isRunning: Bool { state.withLock { $0.sink != nil } }
    var stops: Int { state.withLock { $0.stops } }
    var starts: Int { state.withLock { $0.starts } }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        gate?.wait()
        if fails { throw .engineFailed("scripted failure") }
        state.withLock {
            $0.sink = sink
            $0.ended = ended
            $0.starts += 1
        }
    }

    func stop() {
        state.withLock {
            $0.sink = nil
            $0.stops += 1
        }
    }

    func releaseStart() { gate?.signal() }

    func deliver(_ buffer: CapturedBuffer) {
        state.withLock { $0.sink }?(buffer)
    }

    func end(_ ending: DeviceInput.Ending) {
        state.withLock { $0.ended }?(ending)
    }
}

/// A microphone that delivers from a thread of its own as fast as it can, and whose stop waits
/// for that thread to exit, as `DeviceInput` waits for its consumer's last buffer.
final class ThreadedSource: CaptureSource, @unchecked Sendable {
    private let stopping = Atomic<Bool>(false)
    private let exited = DispatchSemaphore(value: 0)
    private let pcm: AVAudioPCMBuffer
    private let stopCount = Atomic<Int>(0)

    init(pcm: AVAudioPCMBuffer) {
        self.pcm = pcm
    }

    var stops: Int { stopCount.load(ordering: .acquiring) }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        Thread.detachNewThread { [self] in
            var seconds = 10.0
            while !stopping.load(ordering: .acquiring) {
                let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: seconds))
                sink(CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm)))
                seconds += 0.1
            }
            exited.signal()
        }
    }

    func stop() {
        guard !stopping.exchange(true, ordering: .acquiringAndReleasing) else { return }
        exited.wait()
        stopCount.add(1, ordering: .releasing)
    }
}

@Suite struct MicrophoneCaptureTests {
    static let headset = AudioDevice(
        id: 7, uid: "headset", name: "AirPods", isDefault: true, transport: .bluetooth)
    static let builtIn = AudioDevice(
        id: 3, uid: "builtin", name: "MacBook Air Microphone", isDefault: false,
        transport: .builtIn)

    /// A capture whose devices are `sources` by id, bridged to the built-in microphone for
    /// Bluetooth, and authorized; at host time `now` when given, so a test that places audio
    /// against the present never finds it gone stale on a loaded machine.
    private func capture(
        _ sources: [AudioDeviceID: any CaptureSource], now: UInt64? = nil
    ) -> MicrophoneCapture {
        let opened = Mutex(sources)
        return MicrophoneCapture(
            open: { device throws(CaptureError) in
                guard let source = opened.withLock({ $0[device.id] }) else {
                    throw .deviceGone(device)
                }
                return source
            },
            bridge: { $0.transport == .bluetooth ? Self.builtIn : nil },
            authorization: { .authorized },
            hostTime: { now ?? mach_absolute_time() })
    }

    private func tone(
        at start: Double, rate: Double = 48_000, silent: Bool = false
    ) throws
        -> CapturedBuffer
    {
        let pcm = try #require(
            Sine.buffer(
                sampleRate: rate, frames: AVAudioFrameCount(rate / 10),
                amplitudes: [silent ? 0 : 0.3]))
        let time = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: 10 + start / 1000))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    private func drain(_ stream: AsyncStream<CapturedBuffer>) async -> Double {
        var frames = 0.0
        for await buffer in stream {
            #expect(buffer.buffer.format == CaptureStream.format)
            frames += Double(buffer.buffer.frameLength)
        }
        return frames / CaptureStream.format.sampleRate
    }

    /// A take's consumer cancelled while the microphone is delivering stops the microphone
    /// without hanging: the cancel holds the consumer task's lock, so ending the take inside it
    /// waited for a delivery that needed the same lock (Awaaz Dev hung on 2026-10-02).
    @Test func cancellingTheConsumerMidDeliveryNeverHangs() async throws {
        let pcm = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 4_800, amplitudes: [0.3]))
        for _ in 0..<20 {
            let microphone = ThreadedSource(pcm: pcm)
            let capture = capture([Self.builtIn.id: microphone])
            let stream = try await capture.start(device: Self.builtIn)
            let consumer = Task { for await _ in stream {} }
            try await Task.sleep(for: .milliseconds(10))
            let cancelled = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                consumer.cancel()
                cancelled.signal()
            }
            let deadline = ContinuousClock.now + .seconds(10)
            var returned = false
            while !returned || microphone.stops == 0, ContinuousClock.now < deadline {
                returned = returned || cancelled.wait(timeout: .now()) == .success
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(returned, "the cancel hung")
            #expect(microphone.stops == 1, "the microphone was never stopped")
            guard microphone.stops == 1 else { return }
        }
    }

    /// The freeze Awaaz itself hit on 2026-10-02: a double tap's cancel and the release's stop
    /// at the same moment, audio still pouring in. Fifty rounds at varied timings; every one has
    /// to finish both and stop the microphone. A hang never ends, so the ten seconds each
    /// round has is only for a loaded machine.
    @Test func aStopRacingACancelNeverHangs() async throws {
        let pcm = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 4_800, amplitudes: [0.3]))
        for round in 0..<50 {
            let microphone = ThreadedSource(pcm: pcm)
            let capture = capture([Self.builtIn.id: microphone])
            let stream = try await capture.start(device: Self.builtIn)
            let consumer = Task { for await _ in stream {} }
            try await Task.sleep(for: .milliseconds(round % 7))
            let cancelled = DispatchSemaphore(value: 0)
            let stopped = Task { _ = await capture.stop() }
            Thread.detachNewThread {
                consumer.cancel()
                cancelled.signal()
            }
            let deadline = ContinuousClock.now + .seconds(10)
            var returned = false
            while !returned || microphone.stops == 0, ContinuousClock.now < deadline {
                returned = returned || cancelled.wait(timeout: .now()) == .success
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(returned, "the cancel hung in round \(round)")
            #expect(microphone.stops == 1, "the microphone was never stopped in round \(round)")
            guard returned, microphone.stops == 1 else { return }
            await stopped.value
        }
    }

    @Test func stopBeforeStartIsHarmless() async {
        let capture = capture([:])
        #expect(await capture.stop() == nil)
        #expect(capture.failure == nil)
    }

    @Test func aMissingGrantFailsBeforeAnyDeviceIsOpened() async {
        let capture = MicrophoneCapture(
            open: { device throws(CaptureError) in throw .deviceGone(device) },
            bridge: { _ in nil }, authorization: { .denied })
        await #expect(throws: CaptureError.microphoneNotAuthorized(.denied)) {
            _ = try await capture.start(device: Self.builtIn)
        }
    }

    /// A tone buffer of 100 ms that began `ago` seconds before host time `now`, as the ready
    /// microphone hears between takes.
    private func recent(
        _ ago: Double, before now: UInt64, rate: Double = 48_000
    ) throws
        -> CapturedBuffer
    {
        let pcm = try #require(
            Sine.buffer(sampleRate: rate, frames: AVAudioFrameCount(rate / 10), amplitudes: [0.3]))
        let time = AVAudioTime(
            hostTime: now - AVAudioTime.hostTime(forSeconds: ago))
        return CapturedBuffer(buffer: pcm, time: time, level: AudioLevel(measuring: pcm))
    }

    /// The point of the ready microphone: a take on it begins with the audio from just before
    /// its press, hears on live, and leaves the microphone open when it ends.
    @Test func aTakeOnTheReadyMicrophoneHearsTheMomentBeforeItsPress() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let capture = capture([Self.builtIn.id: microphone], now: now)
        await capture.keepReady(on: Self.builtIn)
        #expect(microphone.isRunning)
        // A second of audio before the press, ten buffers ending 0.9 s ago to now.
        for index in 0..<10 {
            microphone.deliver(try recent(Double(10 - index) / 10, before: now))
        }
        let stream = try await capture.start(device: Self.builtIn)
        for index in 0..<3 {
            let start = now + AVAudioTime.hostTime(forSeconds: Double(index) * 0.1)
            microphone.deliver(try recent(0, before: start))
        }
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        // The five buffers ending inside the 450 ms pre-roll, then the three live ones.
        #expect(abs(await drain(stream) - 0.8) < 0.002)
        #expect(microphone.stops == 0)
        #expect(microphone.isRunning)
        #expect(microphone.starts == 1)
    }

    /// A take that muted other audio at its press hears nothing from before it: that audio is
    /// the video that was playing.
    @Test func aTakeWithoutPreRollHearsOnlyFromItsPress() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let capture = capture([Self.builtIn.id: microphone], now: now)
        await capture.keepReady(on: Self.builtIn)
        for index in 0..<10 {
            microphone.deliver(try recent(Double(10 - index) / 10, before: now))
        }
        let stream = try await capture.start(device: Self.builtIn, from: now, preRoll: false)
        for index in 0..<3 {
            let start = now + AVAudioTime.hostTime(forSeconds: Double(index) * 0.1)
            microphone.deliver(try recent(0, before: start))
        }
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        // The three live buffers alone.
        #expect(abs(await drain(stream) - 0.3) < 0.002)
        #expect(microphone.isRunning)
    }

    /// The next take on the ready microphone hears only what came after the last one ended.
    @Test func theReadyMicrophoneServesTakeAfterTake() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let capture = capture([Self.builtIn.id: microphone], now: now)
        await capture.keepReady(on: Self.builtIn)
        microphone.deliver(try recent(0.1, before: now))
        let first = try await capture.start(device: Self.builtIn)
        microphone.deliver(try recent(0, before: now))
        await capture.stop()
        #expect(abs(await drain(first) - 0.2) < 0.002)
        microphone.deliver(try recent(0, before: now))
        let second = try await capture.start(device: Self.builtIn)
        await capture.stop()
        #expect(abs(await drain(second) - 0.1) < 0.002)
        #expect(microphone.starts == 1)
    }

    /// A Bluetooth headset is never held open: that holds it in its call profile.
    @Test func aBluetoothHeadsetIsNeverKeptReady() async {
        let headset = ScriptedSource()
        let capture = capture([Self.headset.id: headset])
        await capture.keepReady(on: Self.headset)
        #expect(!headset.isRunning)
        #expect(headset.starts == 0)
    }

    /// A ready microphone that went quiet, as after a sleep, is closed and the take opens it anew.
    @Test func aReadyMicrophoneThatWentQuietIsOpenedAnewForTheTake() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let capture = capture([Self.builtIn.id: microphone], now: now)
        await capture.keepReady(on: Self.builtIn)
        microphone.deliver(try recent(2, before: now))
        let stream = try await capture.start(device: Self.builtIn)
        #expect(microphone.starts == 2)
        microphone.deliver(try recent(0, before: now))
        await capture.stop()
        #expect(abs(await drain(stream) - 0.1) < 0.002)
    }

    /// Closing the ready microphone, as Pause Listening and the setting do, stops it.
    @Test func keepingNothingReadyClosesTheMicrophone() async {
        let microphone = ScriptedSource()
        let capture = capture([Self.builtIn.id: microphone])
        await capture.keepReady(on: Self.builtIn)
        await capture.keepReady(on: nil)
        #expect(!microphone.isRunning)
        #expect(microphone.stops == 1)
    }

    @Test func aPlainTakeStreamsItsMicrophoneAndStopsIt() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.builtIn.id: microphone])
        let stream = try await capture.start(device: Self.builtIn)
        for index in 0..<5 { microphone.deliver(try tone(at: Double(index) * 100)) }
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        #expect(abs(await drain(stream) - 0.5) < 0.001)
        #expect(microphone.stops == 1)
        #expect(capture.failure == nil)
    }

    /// The bridge runs before `start` returns, while the headset is still starting; the
    /// headset takes over once its audio is real, the bridge is stopped, and the take is whole.
    @Test func aBluetoothTakeStartsOnTheBridgeAndHandsOverToTheHeadset() async throws {
        let headset = ScriptedSource(holdsStart: true)
        let bridge = ScriptedSource()
        let capture = capture([Self.headset.id: headset, Self.builtIn.id: bridge])
        let stream = try await capture.start(device: Self.headset)
        #expect(bridge.isRunning)
        #expect(!headset.isRunning)
        for index in 0..<5 { bridge.deliver(try tone(at: Double(index) * 100)) }
        headset.releaseStart()
        #expect(await eventually { headset.isRunning })
        for index in 0..<3 {
            headset.deliver(try tone(at: Double(index) * 100, rate: 24_000, silent: true))
        }
        for index in 5..<12 {
            bridge.deliver(try tone(at: Double(index) * 100))
            headset.deliver(try tone(at: Double(index) * 100, rate: 24_000))
        }
        #expect(await eventually { !bridge.isRunning })
        let summary = try #require(await capture.stop())
        #expect(abs(await drain(stream) - 1.2) < 0.002)
        #expect(headset.stops == 1)
        // The bridge carried the take until the headset's audio was real, after its zeros.
        #expect(summary.device == Self.headset)
        let bridged = try #require(summary.bridged)
        #expect(bridged >= .seconds(1) && bridged < .milliseconds(1200))
    }

    @Test func aTakeOverBeforeTheHeadsetStartedStopsTheHeadsetOnceItHas() async throws {
        let headset = ScriptedSource(holdsStart: true)
        let bridge = ScriptedSource()
        let capture = capture([Self.headset.id: headset, Self.builtIn.id: bridge])
        let stream = try await capture.start(device: Self.headset)
        bridge.deliver(try tone(at: 0))
        await capture.stop()
        #expect(abs(await drain(stream) - 0.1) < 0.001)
        headset.releaseStart()
        #expect(await eventually { headset.stops == 1 })
        #expect(!headset.isRunning)
    }

    @Test func aHeadsetThatNeverStartsLeavesTheTakeOnTheBridge() async throws {
        let headset = ScriptedSource(fails: true)
        let bridge = ScriptedSource()
        let capture = capture([Self.headset.id: headset, Self.builtIn.id: bridge])
        let stream = try await capture.start(device: Self.headset)
        for index in 0..<8 { bridge.deliver(try tone(at: Double(index) * 100)) }
        let summary = try #require(await capture.stop())
        #expect(abs(await drain(stream) - 0.8) < 0.001)
        #expect(capture.failure == nil)
        #expect(summary.device == Self.headset)
        // The bridge carried all of it.
        let bridged = try #require(summary.bridged)
        #expect(bridged > .milliseconds(799) && bridged < .milliseconds(801))
    }

    /// A headset entering its call profile changes rate: the capture opens it again and the
    /// take carries on in one format.
    @Test func aMicrophoneThatChangesRateIsOpenedAgain() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.builtIn.id: microphone])
        let stream = try await capture.start(device: Self.builtIn)
        microphone.deliver(try tone(at: 0))
        microphone.end(.formatChanged)
        #expect(await eventually { microphone.stops == 1 && microphone.isRunning })
        microphone.deliver(try tone(at: 100, rate: 24_000))
        await capture.stop()
        #expect(abs(await drain(stream) - 0.2) < 0.002)
        #expect(capture.failure == nil)
    }

    @Test func aMicrophoneThatLeavesEndsTheTake() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.builtIn.id: microphone])
        let stream = try await capture.start(device: Self.builtIn)
        microphone.deliver(try tone(at: 0))
        microphone.end(.gone)
        #expect(abs(await drain(stream) - 0.1) < 0.001)
        #expect(capture.failure == .deviceGone(Self.builtIn))
    }

    @Test func aSecondStartWhileRunningIsRefused() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.builtIn.id: microphone])
        // Dropping a take's stream ends the take, so this one is kept until the end.
        let stream = try await capture.start(device: Self.builtIn)
        await #expect(throws: CaptureError.alreadyRunning) {
            _ = try await capture.start(device: Self.builtIn)
        }
        await capture.stop()
        _ = await drain(stream)
    }
}

extension MicrophoneCaptureTests {
    /// 100 ms of tone starting at `hostTime`.
    private func tone(atHostTime hostTime: UInt64) throws -> CapturedBuffer {
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3]))
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: hostTime), level: AudioLevel(measuring: pcm))
    }

    /// A capture on `microphone` whose stop waits out `tail` on `clock`, released at host time
    /// `release`: the test places its audio against the release and moves the time on itself,
    /// so a loaded machine running it slowly never passes the stop's deadline.
    private func capture(
        on microphone: ScriptedSource, tail: ReleaseTail, clock: TestClock, release: UInt64
    ) -> MicrophoneCapture {
        MicrophoneCapture(
            open: { _ throws(CaptureError) in microphone }, bridge: { _ in nil },
            authorization: { .authorized }, tail: { _ in tail }, clock: clock,
            hostTime: { release })
    }

    /// Wakes the stop from its poll and waits until it has looked at what it heard and polls
    /// again or has ended. Returns whether it is still listening.
    private func pollOnce(_ clock: TestClock, _ microphone: ScriptedSource) async -> Bool {
        await clock.advance(by: .milliseconds(5))
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || microphone.stops > 0 }
        return microphone.stops == 0
    }

    /// The last word is still arriving at the release: the stop waits for the audio past it.
    @Test func aStopKeepsListeningForTheAudioAfterIt() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let release = mach_absolute_time()
        let capture = capture(
            on: microphone, tail: .fixed(.milliseconds(150)), clock: clock, release: release)
        let stream = try await capture.start(device: Self.builtIn)
        let stopping = Task { _ = await capture.stop() }
        #expect(await clock.run(budget: .zero) { clock.sleeping == 1 })
        // Audio from the release to 100 ms on: not yet past the stop's tail.
        microphone.deliver(try tone(atHostTime: release))
        #expect(await pollOnce(clock, microphone))
        microphone.deliver(
            try tone(atHostTime: release + AVAudioTime.hostTime(forSeconds: 0.1)))
        #expect(await pollOnce(clock, microphone) == false)
        await stopping.value
        #expect(microphone.stops == 1)
        #expect(abs(await drain(stream) - 0.2) < 0.002)
    }

    @Test func aStopGivesUpOnAudioThatStoppedComing() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let capture = capture(
            on: microphone, tail: .fixed(.milliseconds(100)), clock: clock,
            release: mach_absolute_time())
        let stream = try await capture.start(device: Self.builtIn)
        let stopping = Task { _ = await capture.stop() }
        #expect(await clock.run { microphone.stops > 0 })
        await stopping.value
        // The clock moves only from one poll to the next, so the stop ended at the first poll
        // past its deadline.
        let deadline = Duration.milliseconds(100) + MicrophoneCapture.tailGrace
        #expect(clock.now.offset >= deadline && clock.now.offset < deadline + .milliseconds(10))
        _ = await drain(stream)
    }

    @Test func aBluetoothHeadsetKeepsAFixedLongerTail() {
        let headset = MicrophoneCapture.tail(for: Self.headset)
        #expect(headset.quiet == nil)
        #expect(headset.minimum > MicrophoneCapture.tail(for: Self.builtIn).maximum)
    }

    /// 100 ms of silence starting at `hostTime`.
    private func silence(atHostTime hostTime: UInt64) throws -> CapturedBuffer {
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0]))
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: hostTime), level: AudioLevel(measuring: pcm))
    }

    private static let quietTail = ReleaseTail(
        minimum: .milliseconds(40), quiet: .milliseconds(60), maximum: .seconds(2))

    /// The voice stopped before the release: the stop ends once the quiet after it is heard,
    /// long before the tail's maximum.
    @Test func aStopEndsOnceTheVoiceHasGoneQuiet() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let release = mach_absolute_time()
        let capture = capture(
            on: microphone, tail: Self.quietTail, clock: clock, release: release)
        let stream = try await capture.start(device: Self.builtIn)
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        microphone.deliver(try tone(atHostTime: release - tenth))
        let stopping = Task { _ = await capture.stop() }
        microphone.deliver(try silence(atHostTime: release))
        microphone.deliver(try silence(atHostTime: release + tenth))
        #expect(await clock.run { microphone.stops > 0 })
        await stopping.value
        #expect(clock.now.offset < Self.quietTail.maximum)
        _ = await drain(stream)
    }

    /// The voice runs on past the release: the take keeps listening until it stops, then ends
    /// on the quiet after it rather than at the tail's maximum.
    @Test func aVoiceStillGoingPastTheReleaseKeepsTheTakeListening() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let release = mach_absolute_time()
        let capture = capture(
            on: microphone, tail: Self.quietTail, clock: clock, release: release)
        let stream = try await capture.start(device: Self.builtIn)
        let stopping = Task { _ = await capture.stop() }
        #expect(await clock.run(budget: .zero) { clock.sleeping == 1 })
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        microphone.deliver(try tone(atHostTime: release))
        #expect(await pollOnce(clock, microphone))
        // The resampler carries the voice's last few milliseconds into the first silence.
        microphone.deliver(try silence(atHostTime: release + tenth))
        microphone.deliver(try silence(atHostTime: release + 2 * tenth))
        #expect(await clock.run { microphone.stops > 0 })
        await stopping.value
        #expect(clock.now.offset < Self.quietTail.maximum)
        #expect(abs(await drain(stream) - 0.3) < 0.002)
    }
}

/// Polls `condition` until it holds or `timeout` passes; returns whether it held.
func eventually(timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

extension MicrophoneCaptureTests {
    /// The real HAL path on the default input, where the test runner holds the microphone
    /// grant: a take of half a second streams buffers in the take's format.
    @Test(.enabled(if: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized))
    func theDefaultInputCapturesInTheTakesFormat() async throws {
        let capture = MicrophoneCapture()
        let stream = try await capture.start(device: nil)
        try await Task.sleep(for: .milliseconds(500))
        await capture.stop()
        #expect(await drain(stream) > 0.3)
        #expect(capture.failure == nil)
    }
}
