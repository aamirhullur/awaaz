import AVFoundation
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

// ADR 0003 D130
final class ScriptedSource: CaptureSource {
    private struct State {
        var sink: (@Sendable (CapturedBuffer) -> Void)?
        var ended: (@Sendable (DeviceInput.Ending) -> Void)?
        var starts = 0
        var stops = 0
        var entered = 0
        var heldBack: [CapturedBuffer] = []
    }

    private let state = Mutex(State())
    private let gate: DispatchSemaphore?
    // ADR 0003 D232
    private let stopGate: DispatchSemaphore?
    private let fails: Bool

    init(holdsStart: Bool = false, holdsStop: Bool = false, fails: Bool = false) {
        gate = holdsStart ? DispatchSemaphore(value: 0) : nil
        stopGate = holdsStop ? DispatchSemaphore(value: 0) : nil
        self.fails = fails
    }

    var isRunning: Bool { state.withLock { $0.sink != nil } }
    var stops: Int { state.withLock { $0.stops } }
    var starts: Int { state.withLock { $0.starts } }
    var entered: Int { state.withLock { $0.entered } }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        state.withLock { $0.entered += 1 }
        if let gate {
            if onSwiftPool {
                Issue.record("a held start would hold a thread of the Swift pool")
            } else {
                gate.wait()
            }
        }
        if fails { throw .engineFailed("scripted failure") }
        state.withLock {
            $0.sink = sink
            $0.ended = ended
            $0.starts += 1
        }
    }

    func stop() {
        // ADR 0003 D72
        let (sink, last) = state.withLock { state in
            defer { state.heldBack = [] }
            return (state.sink, state.heldBack)
        }
        for buffer in last { sink?(buffer) }
        stopGate?.wait()
        state.withLock {
            $0.sink = nil
            $0.stops += 1
        }
    }

    func holdBack(_ buffer: CapturedBuffer) {
        state.withLock { $0.heldBack.append(buffer) }
    }

    func releaseStart() { gate?.signal() }

    func releaseStop() { stopGate?.signal() }

    func deliver(_ buffer: CapturedBuffer) {
        state.withLock { $0.sink }?(buffer)
    }

    func end(_ ending: DeviceInput.Ending) {
        state.withLock { $0.ended }?(ending)
    }
}

// ADR 0013 D101
final class Tally: Sendable {
    private let count = Atomic<Int>(0)

    var value: Int { count.load(ordering: .acquiring) }

    func add() { count.add(1, ordering: .releasing) }
}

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

    // ADR 0013 D102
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

    // ADR 0003 D131
    @Test func cancellingTheConsumerMidDeliveryNeverHangs() async throws {
        let pcm = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 4_800, amplitudes: [0.3]))
        for _ in 0..<20 {
            let microphone = ThreadedSource(pcm: pcm)
            let capture = capture([Self.builtIn.id: microphone])
            let stream = try await capture.start(device: Self.builtIn)
            let delivered = Tally()
            let consumer = Task { for await _ in stream { delivered.add() } }
            try #require(await eventually { delivered.value > 0 })
            let cancelled = Tally()
            Thread.detachNewThread {
                consumer.cancel()
                cancelled.add()
            }
            #expect(await eventually { cancelled.value == 1 }, "the cancel hung")
            #expect(await eventually { microphone.stops == 1 }, "the microphone was never stopped")
            guard cancelled.value == 1, microphone.stops == 1 else { return }
        }
    }

    // ADR 0003 D132
    @Test func aStopRacingACancelNeverHangs() async throws {
        let pcm = try #require(
            Sine.buffer(sampleRate: 48_000, frames: 4_800, amplitudes: [0.3]))
        for round in 0..<50 {
            let microphone = ThreadedSource(pcm: pcm)
            let capture = capture([Self.builtIn.id: microphone])
            let stream = try await capture.start(device: Self.builtIn)
            let delivered = Tally()
            let consumer = Task { for await _ in stream { delivered.add() } }
            try #require(await eventually { delivered.value >= round % 7 })
            let cancelled = Tally()
            let stopped = Task { _ = await capture.stop() }
            Thread.detachNewThread {
                consumer.cancel()
                cancelled.add()
            }
            #expect(await eventually { cancelled.value == 1 }, "the cancel hung in round \(round)")
            #expect(
                await eventually { microphone.stops == 1 },
                "the microphone was never stopped in round \(round)")
            guard cancelled.value == 1, microphone.stops == 1 else { return }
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

    // ADR 0003 D133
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

    // ADR 0003 D134
    @Test func aTakeOnTheReadyMicrophoneHearsTheMomentBeforeItsPress() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let capture = capture([Self.builtIn.id: microphone], now: now)
        await capture.keepReady(on: Self.builtIn)
        #expect(microphone.isRunning)
        for index in 0..<10 {
            microphone.deliver(try recent(Double(10 - index) / 10, before: now))
        }
        let stream = try await capture.start(device: Self.builtIn)
        for index in 0..<3 {
            let start = now + AVAudioTime.hostTime(forSeconds: Double(index) * 0.1)
            microphone.deliver(try recent(0, before: start))
        }
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        #expect(abs(await drain(stream) - 0.8) < 0.002)
        #expect(microphone.stops == 0)
        #expect(microphone.isRunning)
        #expect(microphone.starts == 1)
    }

    // ADR 0003 D135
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
        #expect(abs(await drain(stream) - 0.3) < 0.002)
        #expect(microphone.isRunning)
    }

    // ADR 0003 D136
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

    // ADR 0003 D137
    @Test func aBluetoothHeadsetIsNeverKeptReady() async {
        let headset = ScriptedSource()
        let capture = capture([Self.headset.id: headset])
        await capture.keepReady(on: Self.headset)
        #expect(!headset.isRunning)
        #expect(headset.starts == 0)
    }

    // ADR 0003 D138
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

    // ADR 0003 D139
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
        #expect(summary.device == Self.headset)
        let bridged = try #require(summary.bridged)
        #expect(bridged >= .seconds(1) && bridged < .milliseconds(1200))
    }

    // ADR 0012 D65
    @Test func aHeldMicrophoneStartHoldsNoPoolThreadAndAStopWaitsForIt() async throws {
        let microphone = ScriptedSource(holdsStart: true)
        let clock = TestClock()
        let capture = capture(
            on: microphone, tail: .fixed(.milliseconds(100)), clock: clock,
            release: mach_absolute_time())
        let starting = Task { try await capture.start(device: Self.builtIn) }
        try #require(await eventually { microphone.entered == 1 })
        let stopping = Task { await capture.stop() }
        microphone.releaseStart()
        let stream = try await starting.value
        #expect(await clock.run { microphone.stops > 0 })
        let summary = await stopping.value
        #expect(summary?.device == Self.builtIn, "the stop ended the take the start began")
        #expect(microphone.stops == 1)
        #expect(!microphone.isRunning)
        let tail = Duration.milliseconds(100) + MicrophoneCapture.tailGrace
        #expect(clock.now.offset >= tail, "the stop waited out the release tail")
        #expect(await drain(stream) == 0)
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
        let bridged = try #require(summary.bridged)
        #expect(bridged > .milliseconds(799) && bridged < .milliseconds(801))
    }

    // ADR 0003 D140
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
        // ADR 0013 D103
        let stream = try await capture.start(device: Self.builtIn)
        await #expect(throws: CaptureError.alreadyRunning) {
            _ = try await capture.start(device: Self.builtIn)
        }
        await capture.stop()
        _ = await drain(stream)
    }
}

extension MicrophoneCaptureTests {
    private func tone(atHostTime hostTime: UInt64) throws -> CapturedBuffer {
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0.3]))
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: hostTime), level: AudioLevel(measuring: pcm))
    }

    // ADR 0013 D104
    private func capture(
        on microphone: ScriptedSource, tail: ReleaseTail, clock: TestClock, release: UInt64
    ) -> MicrophoneCapture {
        MicrophoneCapture(
            open: { _ throws(CaptureError) in microphone }, bridge: { _ in nil },
            authorization: { .authorized }, tail: { _ in tail }, clock: clock,
            hostTime: { release })
    }

    private func pollOnce(_ clock: TestClock, _ microphone: ScriptedSource) async -> Bool {
        await clock.advance(by: .milliseconds(5))
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || microphone.stops > 0 }
        return microphone.stops == 0
    }

    // ADR 0003 D141
    @Test func aStopKeepsListeningForTheAudioAfterIt() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let release = mach_absolute_time()
        let capture = capture(
            on: microphone, tail: .fixed(.milliseconds(150)), clock: clock, release: release)
        let stream = try await capture.start(device: Self.builtIn)
        let stopping = Task { _ = await capture.stop() }
        #expect(await clock.run(budget: .zero) { clock.sleeping == 1 })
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
        let deadline = Duration.milliseconds(100) + MicrophoneCapture.tailGrace
        #expect(clock.now.offset >= deadline && clock.now.offset < deadline + .milliseconds(10))
        _ = await drain(stream)
    }

    @Test func aBluetoothHeadsetKeepsAFixedLongerTail() {
        let headset = MicrophoneCapture.tail(for: Self.headset)
        #expect(headset.quiet == nil)
        #expect(headset.minimum > MicrophoneCapture.tail(for: Self.builtIn).maximum)
    }

    private func silence(atHostTime hostTime: UInt64) throws -> CapturedBuffer {
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 4800, amplitudes: [0]))
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: hostTime), level: AudioLevel(measuring: pcm))
    }

    private static let quietTail = ReleaseTail(
        minimum: .milliseconds(40), quiet: .milliseconds(60), maximum: .seconds(2))

    // ADR 0003 D142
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

    // ADR 0003 D143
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
        // ADR 0003 D144
        microphone.deliver(try silence(atHostTime: release + tenth))
        microphone.deliver(try silence(atHostTime: release + 2 * tenth))
        #expect(await clock.run { microphone.stops > 0 })
        await stopping.value
        #expect(clock.now.offset < Self.quietTail.maximum)
        #expect(abs(await drain(stream) - 0.3) < 0.002)
    }
}

extension MicrophoneCaptureTests {
    // ADR 0013 D105
    @Test(.enabled(if: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized))
    func theDefaultInputCapturesInTheTakesFormat() async throws {
        let capture = MicrophoneCapture()
        let stream = try await capture.start(device: nil)
        var heard = 0.0
        for await buffer in stream {
            #expect(buffer.buffer.format == CaptureStream.format)
            heard += Double(buffer.buffer.frameLength) / CaptureStream.format.sampleRate
            if heard > 0.3 { break }
        }
        await capture.stop()
        #expect(heard > 0.3)
        #expect(capture.failure == nil)
    }
}
