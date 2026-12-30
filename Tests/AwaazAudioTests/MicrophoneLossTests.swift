import AVFoundation
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

// ADR 0003 D226
final class LeavingSource: CaptureSource {
    private let ending: DeviceInput.Ending
    private let running = Atomic<Bool>(false)

    init(_ ending: DeviceInput.Ending) {
        self.ending = ending
    }

    var isRunning: Bool { running.load(ordering: .acquiring) }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        running.store(true, ordering: .releasing)
        ended(ending)
    }

    func stop() { running.store(false, ordering: .releasing) }
}

// ADR 0003 D225
@Suite struct MicrophoneLossTests {
    static let desk = AudioDevice(
        id: 21, uid: "desk", name: "Desk Microphone", isDefault: true, transport: .usb)
    static let travel = AudioDevice(
        id: 22, uid: "travel", name: "Travel Microphone", isDefault: false, transport: .usb)
    static let builtIn = AudioDevice(
        id: 3, uid: "builtin", name: "Laptop Microphone", isDefault: false, transport: .builtIn)
    static let headset = AudioDevice(
        id: 7, uid: "headset", name: "Headset", isDefault: false, transport: .bluetooth)

    final class Moves: Sendable {
        private let changes = Mutex<[CaptureChange]>([])

        var all: [AudioDevice] {
            changes.withLock { $0 }.compactMap { change -> AudioDevice? in
                guard case .moved(let device) = change else { return nil }
                return device
            }
        }

        var endings: [CaptureChange] {
            changes.withLock { $0 }.filter { change -> Bool in
                guard case .ended = change else { return false }
                return true
            }
        }

        func add(_ change: CaptureChange) { changes.withLock { $0.append(change) } }
    }

    private func capture(
        _ sources: [AudioDeviceID: any CaptureSource], next order: [AudioDevice] = [],
        bridged: Bool = true, tail: ReleaseTail = .fixed(.zero),
        stopLimit: DispatchTimeInterval = .seconds(60),
        clock: TestClock = TestClock(), now: UInt64? = nil
    ) -> MicrophoneCapture {
        MicrophoneCapture(
            open: { device throws(CaptureError) in
                guard let source = sources[device.id] else { throw .deviceGone(device) }
                return source
            },
            bridge: { bridged && $0.transport == .bluetooth ? Self.builtIn : nil },
            authorization: { .authorized },
            next: { _, left in order.first { !left.contains($0.uid) } },
            tail: { _ in tail }, stopLimit: stopLimit, clock: clock,
            hostTime: { now ?? mach_absolute_time() })
    }

    private func start(
        _ capture: MicrophoneCapture, on device: AudioDevice, moves: Moves = Moves()
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await capture.start(
            device: device, pressed: .now, preRoll: true, priority: [],
            changed: { moves.add($0) })
    }

    private func host(_ seconds: Double) -> UInt64 { AVAudioTime.hostTime(forSeconds: seconds) }

    private func block(
        _ number: Int, rate: Double = 48_000, at time: UInt64? = nil
    ) throws -> CapturedBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let frames = AVAudioFrameCount(rate / 10)
        let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        pcm.frameLength = frames
        let data = try #require(pcm.floatChannelData?[0])
        for frame in 0..<Int(frames) { data[frame] = Float(number) / 10 }
        let start = time ?? AVAudioTime.hostTime(forSeconds: 10 + Double(number) / 10)
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: start), level: AudioLevel(measuring: pcm))
    }

    private func samples(_ stream: AsyncStream<CapturedBuffer>) async -> [Float] {
        var samples: [Float] = []
        var frames: AVAudioFramePosition = 0
        for await captured in stream {
            #expect(captured.buffer.format == CaptureStream.format)
            #expect(captured.time.sampleTime == frames, "the take is one timeline")
            frames += AVAudioFramePosition(captured.buffer.frameLength)
            guard let data = captured.buffer.floatChannelData?[0] else { continue }
            samples += UnsafeBufferPointer(start: data, count: Int(captured.buffer.frameLength))
        }
        return samples
    }

    private func numbers(_ stream: AsyncStream<CapturedBuffer>) async -> [Int] {
        let samples = await samples(stream)
        let length = Int(CaptureStream.format.sampleRate / 10)
        let blocks = Int((Double(samples.count) / Double(length)).rounded())
        #expect(abs(samples.count - blocks * length) < length / 20, "no block is cut short")
        return (0..<blocks).map { block in
            let middle = min(block * length + length / 2, samples.count - 1)
            return Int((samples[middle] * 10).rounded())
        }
    }

    // ADR 0003 D225
    @Test(arguments: [48_000.0, 24_000, 16_000])
    func aTakeCarriesOnWithTheNextMicrophone(rate: Double) async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        for number in 1...3 { first.deliver(try block(number)) }
        first.end(.gone)
        #expect(await eventually { second.isRunning })
        #expect(first.stops == 1)
        for number in 4...6 { second.deliver(try block(number, rate: rate)) }
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(await numbers(stream) == [1, 2, 3, 4, 5, 6])
        #expect(capture.failure == nil)
        #expect(moves.all == [Self.builtIn])
        #expect(second.stops == 1)
    }

    // ADR 0003 D96
    @Test func theLastAudioAMicrophoneHeldIsKept() async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn])
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.holdBack(try block(2))
        first.end(.gone)
        #expect(await eventually { second.isRunning })
        second.deliver(try block(3))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
    }

    @Test func aSecondLossMovesToTheThirdMicrophone() async throws {
        let sources = [ScriptedSource(), ScriptedSource(), ScriptedSource()]
        let order = [Self.desk, Self.travel, Self.builtIn]
        let capture = capture(
            [order[0].id: sources[0], order[1].id: sources[1], order[2].id: sources[2]],
            next: order)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        sources[0].deliver(try block(1))
        sources[0].end(.gone)
        #expect(await eventually { sources[1].isRunning })
        sources[1].deliver(try block(2))
        sources[1].end(.gone)
        #expect(await eventually { sources[2].isRunning })
        sources[2].deliver(try block(3))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(moves.all == [Self.travel, Self.builtIn])
        #expect(capture.failure == nil)
    }

    @Test func aNextMicrophoneThatRefusesIsPassedOver() async throws {
        let (first, last) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [
                Self.desk.id: first, Self.travel.id: ScriptedSource(fails: true),
                Self.builtIn.id: last,
            ], next: [Self.desk, Self.travel, Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        #expect(await eventually { last.isRunning })
        last.deliver(try block(2))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
        #expect(moves.all == [Self.builtIn])
    }

    // ADR 0003 D227
    @Test func theLastMicrophoneLeavingEndsTheTakeWithAllItsAudio() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.desk.id: microphone], next: [Self.desk], now: host(10.4))
        let stream = try await start(capture, on: Self.desk)
        microphone.deliver(try block(1))
        microphone.holdBack(try block(2))
        microphone.end(.gone)
        #expect(await eventually { capture.failure == .deviceGone(Self.desk) })
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(await capture.stop() == nil)
        #expect(await numbers(stream) == [1, 2])
    }

    // ADR 0003 D225
    @Test(arguments: [DeviceInput.Ending.gone, .formatChanged])
    func microphonesThatKeepLeavingCannotLoop(ending: DeviceInput.Ending) async throws {
        let first = ScriptedSource()
        let opened = Mutex<[LeavingSource]>([])
        let capture = MicrophoneCapture(
            open: { device throws(CaptureError) in
                if device == Self.desk { return first }
                let source = LeavingSource(ending)
                opened.withLock { $0.append(source) }
                return source
            },
            bridge: { _ in nil }, authorization: { .authorized },
            next: { _, left in
                AudioDevice(
                    id: AudioDeviceID(100 + left.count), uid: "flaps-\(left.count)", name: "Flaps",
                    isDefault: false, transport: .usb)
            })
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.end(.gone)
        #expect(await eventually { capture.failure != nil })
        await capture.stop()
        #expect(await numbers(stream) == [1])
        let sources = opened.withLock { $0 }
        #expect(sources.count == MicrophoneCapture.openingLimit)
        #expect(!sources.contains { $0.isRunning })
    }

    @Test func aMicrophoneThatIsHeardMayChangeItsRateAnyNumberOfTimes() async throws {
        let microphone = ScriptedSource()
        let capture = capture([Self.desk.id: microphone], next: [Self.desk])
        let stream = try await start(capture, on: Self.desk)
        let changes = MicrophoneCapture.openingLimit + 4
        for change in 1...changes {
            microphone.deliver(try block(change))
            microphone.end(.formatChanged)
            try #require(await eventually { microphone.starts == change + 1 })
        }
        microphone.deliver(try block(changes + 1))
        await capture.stop()
        #expect(await numbers(stream) == Array(1...changes + 1))
        #expect(capture.failure == nil)
    }

    // ADR 0003 D93
    @Test func aReadyMicrophoneThatLeavesIsFollowedByTheNext() async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let now = mach_absolute_time()
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            now: now)
        await capture.keepReady(on: Self.desk)
        first.deliver(try block(1, at: now - 2 * tenth))
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(2, at: now - tenth))
        first.holdBack(try block(3, at: now))
        first.end(.gone)
        #expect(await eventually { second.isRunning })
        second.deliver(try block(4, at: now + tenth))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3, 4])
        #expect(!second.isRunning)
        #expect(!first.isRunning)
    }

    // ADR 0003 D96
    @Test func aReadyMicrophoneThatChangesItsRateCarriesOn() async throws {
        let microphone = ScriptedSource()
        let now = mach_absolute_time()
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        let capture = capture([Self.desk.id: microphone], next: [Self.desk], now: now)
        await capture.keepReady(on: Self.desk)
        microphone.deliver(try block(1, at: now - 2 * tenth))
        let stream = try await start(capture, on: Self.desk)
        microphone.deliver(try block(2, at: now - tenth))
        microphone.end(.formatChanged)
        #expect(await eventually { microphone.starts == 2 })
        microphone.deliver(try block(3, rate: 24_000, at: now))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(capture.failure == nil)
    }

    // ADR 0003 D226
    @Test func aMicrophoneThatLeavesWhileItOpensIsFollowedByTheNext() async throws {
        let second = ScriptedSource()
        let capture = capture(
            [Self.desk.id: LeavingSource(.gone), Self.builtIn.id: second],
            next: [Self.desk, Self.builtIn])
        let stream = try await start(capture, on: Self.desk)
        #expect(await eventually { second.isRunning })
        second.deliver(try block(1))
        await capture.stop()
        #expect(await numbers(stream) == [1])
    }

    // ADR 0003 D225
    @Test func aMicrophoneThatRefusesTheStartGivesWayToTheNext() async throws {
        let (second, last) = (ScriptedSource(fails: true), ScriptedSource())
        let capture = capture(
            [
                Self.desk.id: ScriptedSource(fails: true), Self.travel.id: second,
                Self.builtIn.id: last,
            ], next: [Self.desk, Self.travel, Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        #expect(last.isRunning)
        #expect(moves.all == [Self.builtIn])
        last.deliver(try block(1))
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        #expect(await numbers(stream) == [1])
    }

    @Test func aStartEveryMicrophoneRefusesFailsAndTheNextTakeStarts() async throws {
        let microphone = ScriptedSource()
        let sources = Mutex<[AudioDeviceID: any CaptureSource]>([
            Self.desk.id: ScriptedSource(fails: true)
        ])
        let capture = MicrophoneCapture(
            open: { device throws(CaptureError) in
                guard let source = sources.withLock({ $0[device.id] }) else {
                    throw .deviceGone(device)
                }
                return source
            },
            bridge: { _ in nil }, authorization: { .authorized },
            next: { _, left in left.contains(Self.desk.uid) ? nil : Self.desk })
        await #expect(throws: CaptureError.engineFailed("scripted failure")) {
            _ = try await start(capture, on: Self.desk)
        }
        sources.withLock { $0[Self.desk.id] = microphone }
        let stream = try await start(capture, on: Self.desk)
        microphone.deliver(try block(1))
        await capture.stop()
        #expect(await numbers(stream) == [1])
    }

    // ADR 0003 D235
    @Test(arguments: [(0.2, false), (2.0, true)])
    func aReleaseWhileTheNextMicrophoneOpensKeepsWhatWasHeard(
        after silence: Double, missedWords: Bool
    ) async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource(holdsStart: true))
        defer { second.releaseStart() }
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            now: host(10.2 + silence))
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { second.entered == 1 })
        #expect(
            await capture.stop() == CaptureSummary(device: Self.desk, missedWords: missedWords))
        #expect(await numbers(stream) == [1])
        second.releaseStart()
        #expect(await eventually { second.stops == 1 })
        #expect(!second.isRunning)
    }

    // ADR 0003 D235
    @Test(arguments: [(0.2, false), (2.0, true)])
    func aGapBetweenTwoMicrophonesIsToldWhenItHidesWords(
        of silence: Double, missedWords: Bool
    ) async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            now: host(13))
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.end(.gone)
        #expect(await eventually { second.isRunning })
        second.deliver(try block(2, at: host(10.2 + silence)))
        #expect(
            await capture.stop() == CaptureSummary(device: Self.desk, missedWords: missedWords))
        #expect(await numbers(stream) == [1, 2])
    }

    // ADR 0003 D227
    @Test func aLossInTheReleaseTailEndsTheWaitAndKeepsTheAudio() async throws {
        let microphone = ScriptedSource()
        let clock = TestClock()
        let release = mach_absolute_time()
        let tail = Duration.seconds(2)
        let capture = capture(
            [Self.desk.id: microphone], next: [Self.desk], tail: .fixed(tail), clock: clock,
            now: release)
        let stream = try await start(capture, on: Self.desk)
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        microphone.deliver(try block(1, at: release - tenth))
        let stopping = Task { await capture.stop() }
        try #require(await clock.run(budget: .zero) { clock.sleeping == 1 })
        microphone.deliver(try block(2, at: release))
        microphone.end(.gone)
        try #require(await eventually { capture.failure != nil })
        let ended = Tally()
        let waiting = Task {
            let summary = await stopping.value
            ended.add()
            return summary
        }
        try #require(await clock.run { ended.value == 1 })
        #expect(await waiting.value == CaptureSummary(device: Self.desk))
        #expect(clock.now.offset < tail)
        #expect(await numbers(stream) == [1, 2])
    }

    // ADR 0003 D225
    @Test func aLossInTheReleaseTailIsHeardToItsEndOnTheNextMicrophone() async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        let release = mach_absolute_time()
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            tail: .fixed(.milliseconds(150)), clock: clock, now: release)
        let stream = try await start(capture, on: Self.desk)
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        first.deliver(try block(1, at: release - tenth))
        let stopping = Task { _ = await capture.stop() }
        try #require(await clock.run(budget: .zero) { clock.sleeping == 1 })
        first.end(.gone)
        try #require(await eventually { second.isRunning })
        second.deliver(try block(2, at: release + tenth))
        try #require(await clock.run { second.stops > 0 })
        await stopping.value
        #expect(await numbers(stream) == [1, 2])
        #expect(capture.failure == nil)
    }

    @Test func aTakeAfterALossStartsAnewOnTheSameMicrophone() async throws {
        let (first, second) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            now: host(10.4))
        for take in 1...2 {
            let stream = try await start(capture, on: Self.desk)
            #expect(first.starts == take)
            first.deliver(try block(1))
            first.end(.gone)
            #expect(await eventually { second.starts == take })
            second.deliver(try block(2))
            second.end(.gone)
            #expect(await eventually { capture.failure == .deviceGone(Self.builtIn) })
            #expect(await capture.stop() == CaptureSummary(device: Self.desk))
            #expect(await numbers(stream) == [1, 2])
        }
        let stream = try await start(capture, on: Self.desk)
        #expect(capture.failure == nil)
        first.deliver(try block(3))
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(await numbers(stream) == [3])
    }
}

// ADR 0003 D232
extension MicrophoneLossTests {
    // ADR 0003 D93
    @Test(arguments: [false, true])
    func aStopThatNeverReturnsDoesNotHoldBackTheNextMicrophone(ready: Bool) async throws {
        let (first, second) = (ScriptedSource(holdsStop: true), ScriptedSource())
        defer { first.releaseStop() }
        let now = mach_absolute_time()
        let tenth = AVAudioTime.hostTime(forSeconds: 0.1)
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk, Self.builtIn],
            stopLimit: .seconds(1), now: now)
        let said = try block(1, at: now - tenth)
        if ready {
            await capture.keepReady(on: Self.desk)
            first.deliver(said)
        }
        let stream = try await start(capture, on: Self.desk)
        if !ready { first.deliver(said) }
        first.holdBack(try block(2, at: now))
        first.end(.gone)
        #expect(await eventually { second.isRunning })
        #expect(first.starts == 1)
        first.deliver(try block(9, at: now + tenth))
        second.deliver(try block(3, at: now + 2 * tenth))
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(first.stops == 0)
    }

    @Test(arguments: [DeviceInput.Ending.gone, nil])
    func aStopThatNeverReturnsEndsTheTakeAndTheNextOneStarts(
        ending: DeviceInput.Ending?
    ) async throws {
        let (first, second) = (ScriptedSource(holdsStop: true), ScriptedSource())
        defer { first.releaseStop() }
        let capture = capture(
            [Self.desk.id: first, Self.builtIn.id: second], next: [Self.desk],
            stopLimit: .seconds(1), now: host(10.4))
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.holdBack(try block(2))
        if let ending {
            first.end(ending)
            #expect(await eventually { capture.failure == .deviceGone(Self.desk) })
        }
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(await numbers(stream) == [1, 2])
        let another = try await start(capture, on: Self.builtIn)
        second.deliver(try block(3))
        await capture.stop()
        #expect(await numbers(another) == [3])
        #expect(first.stops == 0)
    }

    @Test func aStopThatReturnsDuringTheNextTakeLeavesThatTakeAlone() async throws {
        let (old, new) = (ScriptedSource(holdsStop: true), ScriptedSource())
        defer { old.releaseStop() }
        let sources = Mutex([old, new])
        let capture = MicrophoneCapture(
            open: { _ in sources.withLock { $0.removeFirst() } }, bridge: { _ in nil },
            authorization: { .authorized }, stopLimit: .milliseconds(10))
        let stream = try await start(capture, on: Self.desk)
        old.deliver(try block(1))
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        let another = try await start(capture, on: Self.desk)
        new.deliver(try block(2))
        old.deliver(try block(9))
        old.end(.gone)
        old.releaseStop()
        #expect(await eventually { old.stops == 1 })
        new.deliver(try block(3))
        #expect(await capture.stop() == CaptureSummary(device: Self.desk))
        #expect(capture.failure == nil)
        #expect(await numbers(stream) == [1])
        #expect(await numbers(another) == [2, 3])
        #expect(new.stops == 1)
    }
}

// ADR 0003 D228
extension MicrophoneLossTests {
    @Test func aHeadsetAndItsBridgeLostAtOnceAreFollowedByTheNext() async throws {
        let (headset, bridge, last) = (ScriptedSource(), ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge, Self.travel.id: last],
            next: [Self.headset, Self.builtIn, Self.travel])
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        #expect(await eventually { headset.isRunning })
        for number in 1...2 { bridge.deliver(try block(number)) }
        headset.end(.gone)
        bridge.end(.gone)
        #expect(await eventually { last.isRunning })
        last.deliver(try block(3))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(moves.all.last == Self.travel)
        #expect(bridge.starts == 1)
        #expect(!headset.isRunning && !bridge.isRunning)
        #expect(capture.failure == nil)
    }

    @Test func aHeadsetLostWhileBridgedLeavesTheTakeOnTheBridge() async throws {
        let (headset, bridge) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge], next: [Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        #expect(await eventually { headset.isRunning })
        bridge.deliver(try block(1))
        headset.deliver(try block(0, rate: 24_000))
        headset.end(.gone)
        #expect(await eventually { headset.stops == 1 })
        #expect(await eventually { moves.all == [Self.builtIn] })
        for number in 2...8 { bridge.deliver(try block(number)) }
        let summary = await capture.stop()
        #expect(summary?.device == Self.headset)
        #expect(await numbers(stream) == Array(1...8))
        #expect(bridge.starts == 1)
        #expect(bridge.stops == 1)
    }

    @Test func aHeadsetLostAfterTheHandoverIsFollowedByTheNext() async throws {
        let (headset, laptop) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: laptop], next: [Self.builtIn])
        let stream = try await start(capture, on: Self.headset)
        #expect(await eventually { headset.isRunning })
        for number in 1...6 {
            laptop.deliver(try block(number))
            headset.deliver(try block(number, rate: 24_000))
        }
        #expect(await eventually { laptop.stops == 1 })
        headset.end(.gone)
        #expect(await eventually { laptop.starts == 2 })
        for number in 7...8 { laptop.deliver(try block(number)) }
        await capture.stop()
        #expect(await numbers(stream) == Array(1...8))
        #expect(!laptop.isRunning)
        #expect(!headset.isRunning)
    }

    @Test func aBridgeLostBeforeTheHeadsetStartsLeavesTheTakeOnTheHeadset() async throws {
        let (headset, bridge) = (ScriptedSource(holdsStart: true), ScriptedSource())
        defer { headset.releaseStart() }
        let capture = capture([Self.headset.id: headset, Self.builtIn.id: bridge])
        let stream = try await start(capture, on: Self.headset)
        for number in 1...2 { bridge.deliver(try block(number)) }
        bridge.end(.gone)
        #expect(await eventually { bridge.stops == 1 })
        headset.releaseStart()
        #expect(await eventually { headset.isRunning })
        headset.deliver(try block(3, rate: 24_000))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(capture.failure == nil)
    }

    @Test func aBridgeLostBeforeAHeadsetThatRefusesIsFollowedByTheNext() async throws {
        let headset = ScriptedSource(holdsStart: true, fails: true)
        defer { headset.releaseStart() }
        let (bridge, last) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge, Self.travel.id: last],
            next: [Self.headset, Self.builtIn, Self.travel])
        let stream = try await start(capture, on: Self.headset)
        bridge.deliver(try block(1))
        bridge.end(.gone)
        #expect(await eventually { bridge.stops == 1 })
        headset.releaseStart()
        #expect(await eventually { last.isRunning })
        last.deliver(try block(2))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
    }

    // ADR 0003 D226
    @Test func aHeadsetLostWhileTheRetiredBridgeReopensIsFollowedByTheNext() async throws {
        let (headset, laptop) = (ScriptedSource(), ScriptedSource(holdsStart: true))
        laptop.releaseStart()
        defer { laptop.releaseStart() }
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: laptop], next: [Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        #expect(await eventually { headset.isRunning })
        laptop.deliver(try block(1))
        laptop.end(.formatChanged)
        try #require(await eventually { laptop.entered == 2 })
        for number in 2...11 { headset.deliver(try block(number, rate: 24_000)) }
        headset.end(.gone)
        #expect(await eventually { headset.stops == 1 })
        laptop.releaseStart()
        laptop.releaseStart()
        #expect(await eventually { laptop.starts == 3 && laptop.isRunning })
        laptop.deliver(try block(12))
        await capture.stop()
        #expect(await numbers(stream) == Array(1...12))
        #expect(moves.all == [Self.builtIn])
        #expect(!laptop.isRunning)
    }

    @Test func aHeadsetLostWhileTheBridgeReopensLeavesTheTakeOnTheBridge() async throws {
        let (headset, bridge) = (ScriptedSource(), ScriptedSource(holdsStart: true))
        bridge.releaseStart()
        defer { bridge.releaseStart() }
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge], next: [Self.builtIn])
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        #expect(await eventually { headset.isRunning })
        bridge.deliver(try block(1))
        bridge.end(.formatChanged)
        try #require(await eventually { bridge.entered == 2 })
        headset.end(.gone)
        #expect(await eventually { headset.stops == 1 })
        bridge.releaseStart()
        #expect(await eventually { moves.all == [Self.builtIn] })
        for number in 2...3 { bridge.deliver(try block(number)) }
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(bridge.starts == 2)
        #expect(!bridge.isRunning)
    }
}

// ADR 0003 D230
extension MicrophoneLossTests {
    static let mixer = AudioDevice(
        id: 30, uid: "mixer", name: "Mixer", isDefault: true, transport: .virtual)
    static let jack = AudioDevice(
        id: 31, uid: "jack", name: "Jack Headset", isDefault: true, transport: .builtIn)

    private func choosing(
        _ sources: [AudioDeviceID: any CaptureSource], among devices: [AudioDevice], lidClosed: Bool
    ) -> MicrophoneCapture {
        MicrophoneCapture(
            open: { device throws(CaptureError) in
                guard let source = sources[device.id] else { throw .deviceGone(device) }
                return source
            },
            bridge: { AudioDevices.bridge(for: $0, from: devices, lidClosed: lidClosed) },
            authorization: { .authorized },
            next: {
                AudioDevices.next(priority: $0, without: $1, from: devices, lidClosed: lidClosed)
            },
            systemDefault: { devices.first(where: \.isDefault) })
    }

    @Test(arguments: [false, true], [1, MicrophoneCapture.openingLimit + 2])
    func aRefusalAtThePressEndsOnTheSystemDefaultWhateverItIs(
        lidClosed: Bool, refusing: Int
    ) async throws {
        let standing = lidClosed ? Self.jack : Self.mixer
        let named = (1...refusing).map { number in
            AudioDevice(
                id: AudioDeviceID(40 + number), uid: "named-\(number)", name: "Named \(number)",
                isDefault: false, transport: .usb)
        }
        let microphone = ScriptedSource()
        let capture = choosing(
            [standing.id: microphone], among: named + [standing], lidClosed: lidClosed)
        let moves = Moves()
        let stream = try await capture.start(
            device: named[0], pressed: .now, preRoll: true, priority: named.map(\.uid),
            changed: { moves.add($0) })
        microphone.deliver(try block(1))
        #expect(await capture.stop() == CaptureSummary(device: standing))
        #expect(await numbers(stream) == [1])
        #expect(moves.all == [standing])
    }

    @Test(arguments: [false, true])
    func aLossMidTakeEndsTheTakeAndDoesNotRecordSilence(lidClosed: Bool) async throws {
        let standing = lidClosed ? Self.jack : Self.mixer
        let (first, silent) = (ScriptedSource(), ScriptedSource())
        let capture = choosing(
            [Self.travel.id: first, standing.id: silent], among: [Self.travel, standing],
            lidClosed: lidClosed)
        let stream = try await start(capture, on: Self.travel)
        first.deliver(try block(1))
        first.end(.gone)
        #expect(await eventually { capture.failure == .deviceGone(Self.travel) })
        await capture.stop()
        #expect(await numbers(stream) == [1])
        #expect(silent.starts == 0)
    }
}

// ADR 0003 D235
extension MicrophoneLossTests {
    @Test func aHeadsetsHeldAudioIsNoGapWhenItsBridgeIsLost() async throws {
        let (headset, bridge) = (ScriptedSource(), ScriptedSource())
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge],
            now: host(11))
        let stream = try await start(capture, on: Self.headset)
        try #require(await eventually { headset.isRunning })
        bridge.deliver(try block(1))
        for number in 3...8 { headset.deliver(try block(number, rate: 24_000)) }
        bridge.end(.gone)
        #expect(await eventually { bridge.stops == 1 })
        headset.deliver(try block(9, rate: 24_000))
        #expect(await capture.stop()?.missedWords == false)
        #expect(await numbers(stream) == [1, 3, 4, 5, 6, 7, 8, 9])
    }
}

// ADR 0003 D234
extension MicrophoneLossTests {
    private func settled(_ capture: MicrophoneCapture) async {
        for _ in 0..<50 { await capture.keepReady(on: nil) }
    }

    private func waits(
        _ capture: MicrophoneCapture, for limit: Duration = .seconds(3), on clock: TestClock
    ) async -> Bool {
        await capture.keepReady(on: nil)
        let deadline = clock.now.advanced(by: limit)
        return await eventually { clock.deadlines.contains(deadline) }
    }

    @Test func aNextMicrophoneThatStaysSilentGivesWayToTheOneAfterIt() async throws {
        let (first, silent, last) = (ScriptedSource(), ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: silent, Self.builtIn.id: last],
            next: [Self.desk, Self.travel, Self.builtIn], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.travel] })
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { last.isRunning })
        #expect(silent.stops == 1)
        last.deliver(try block(2))
        #expect(await eventually { moves.all == [Self.travel, Self.builtIn] })
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
        #expect(moves.endings.isEmpty)
    }

    @Test func aLastMicrophoneThatStaysSilentEndsTheTakeWithItsWords() async throws {
        let (first, silent) = (ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: silent], next: [Self.desk, Self.travel],
            clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.travel] })
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { !moves.endings.isEmpty })
        #expect(moves.endings == [.ended(.deviceGone(Self.travel), heard: true)])
        #expect(await numbers(stream) == [1])
        #expect(!silent.isRunning)
    }

    @Test func aNextMicrophoneThatNeverOpensEndsTheTakeAndTheNextOneStarts() async throws {
        let (first, stuck, other) = (
            ScriptedSource(), ScriptedSource(holdsStart: true), ScriptedSource()
        )
        defer { stuck.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: stuck, Self.builtIn.id: other],
            next: [Self.desk, Self.travel], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { stuck.entered == 1 })
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { !moves.endings.isEmpty })
        #expect(moves.endings == [.ended(.deviceGone(Self.desk), heard: true)])
        #expect(await numbers(stream) == [1])
        let another = try await start(capture, on: Self.builtIn)
        other.deliver(try block(2))
        stuck.releaseStart()
        #expect(await eventually { stuck.stops == 1 })
        #expect(await capture.stop() == CaptureSummary(device: Self.builtIn))
        #expect(await numbers(another) == [2])
    }

    @Test func aHeadsetSlowToOpenAndSlowToDeliverIsWaitedFor() async throws {
        let (first, headset) = (ScriptedSource(), ScriptedSource(holdsStart: true))
        defer { headset.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.headset.id: headset], next: [Self.desk, Self.headset],
            clock: clock)
        let stream = try await start(capture, on: Self.desk)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { headset.entered == 1 })
        try #require(await waits(capture, on: clock))
        let almost = Duration.milliseconds(2900)
        await clock.advance(by: almost)
        headset.releaseStart()
        try #require(await waits(capture, on: clock))
        await clock.advance(by: almost)
        headset.deliver(try block(2, rate: 24_000))
        await clock.advance(by: .seconds(30))
        #expect(headset.isRunning)
        await capture.stop()
        #expect(capture.failure == nil)
        #expect(await numbers(stream) == [1, 2])
    }

    // ADR 0003 D228
    @Test func aBridgeLostBeforeASilentHeadsetIsFollowedByTheNext() async throws {
        let (headset, bridge, last) = (
            ScriptedSource(holdsStart: true), ScriptedSource(), ScriptedSource()
        )
        defer { headset.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.headset.id: headset, Self.builtIn.id: bridge, Self.travel.id: last],
            next: [Self.headset, Self.builtIn, Self.travel], clock: clock)
        let stream = try await start(capture, on: Self.headset)
        bridge.deliver(try block(1))
        bridge.end(.gone)
        try #require(await eventually { bridge.stops == 1 })
        try #require(await waits(capture, on: clock))
        await clock.advance(by: .seconds(1))
        headset.releaseStart()
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { last.isRunning })
        #expect(!headset.isRunning)
        last.deliver(try block(2))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
    }
}

// ADR 0003 D234
extension MicrophoneLossTests {
    @Test func aRateChangeBeforeTheFirstAudioIsWaitedFor() async throws {
        let headset = ScriptedSource()
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.headset.id: headset], next: [Self.headset], bridged: false, clock: clock,
            now: host(14))
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        headset.end(.formatChanged)
        try #require(await eventually { headset.starts == 2 })
        await settled(capture)
        await clock.advance(by: .seconds(60))
        await settled(capture)
        #expect(moves.endings.isEmpty)
        headset.deliver(try block(1, rate: 24_000))
        #expect(await capture.stop() == CaptureSummary(device: Self.headset))
        #expect(await numbers(stream) == [1])
    }

    @Test(arguments: [
        (0.6, true, false), (0.6, false, false), (2.5, true, true), (2.5, false, true),
    ])
    func aRateChangeIsToldWhenItLasts(
        silence: Double, heardAgain: Bool, missedWords: Bool
    ) async throws {
        let headset = ScriptedSource()
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.headset.id: headset], next: [Self.headset], bridged: false, clock: clock,
            now: host(10.2 + silence))
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        headset.deliver(try block(1))
        headset.end(.formatChanged)
        try #require(await eventually { headset.starts == 2 })
        if heardAgain {
            headset.deliver(try block(2, rate: 24_000, at: host(10.2 + silence)))
        }
        #expect(
            await capture.stop()
                == CaptureSummary(device: Self.headset, missedWords: missedWords))
        #expect(await numbers(stream) == (heardAgain ? [1, 2] : [1]))
        #expect(moves.all.isEmpty && moves.endings.isEmpty)
    }

    @Test(arguments: [true, false])
    func aRateChangeThenSilenceGivesWayOnlyAfterALongWait(heardAgain: Bool) async throws {
        let (headset, last) = (ScriptedSource(holdsStart: true), ScriptedSource())
        headset.releaseStart()
        defer { headset.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.headset.id: headset, Self.travel.id: last], next: [Self.headset, Self.travel],
            bridged: false, clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.headset, moves: moves)
        headset.deliver(try block(0))
        headset.end(.formatChanged)
        try #require(await eventually { headset.entered == 2 })
        let almost = Duration.milliseconds(9900)
        try #require(await waits(capture, for: .seconds(10), on: clock))
        await clock.advance(by: almost)
        headset.releaseStart()
        try #require(await waits(capture, for: .seconds(10), on: clock))
        await clock.advance(by: almost)
        await settled(capture)
        #expect(headset.isRunning)
        #expect(last.starts == 0)
        if heardAgain {
            headset.deliver(try block(1, rate: 24_000))
            await clock.advance(by: .seconds(60))
            await settled(capture)
        } else {
            #expect(await clock.run(budget: .seconds(1)) { last.isRunning })
            #expect(!headset.isRunning)
            last.deliver(try block(1))
            #expect(await eventually { moves.all == [Self.travel] })
        }
        await capture.stop()
        #expect(await numbers(stream) == [0, 1])
        #expect(last.starts == (heardAgain ? 0 : 1))
        #expect(moves.endings.isEmpty)
    }

    // ADR 0003 D235
    @Test func aReleaseRightAfterTheTakeEndedByItselfKnowsWhatWasMissed() async throws {
        let (first, silent) = (ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: silent], next: [Self.desk, Self.travel],
            clock: clock, now: host(14))
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.travel] })
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { !moves.endings.isEmpty })
        #expect(await capture.stop() == CaptureSummary(device: Self.desk, missedWords: true))
        #expect(await numbers(stream) == [1])
    }

    // ADR 0003 D236
    @Test func aMicrophoneBehindOneThatHangsIsOpened() async throws {
        let (first, stuck, healthy) = (
            ScriptedSource(), ScriptedSource(holdsStart: true), ScriptedSource()
        )
        defer { stuck.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: stuck, Self.builtIn.id: healthy],
            next: [Self.desk, Self.travel, Self.builtIn], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { stuck.entered == 1 })
        try #require(await waits(capture, on: clock))
        #expect(
            await clock.run(budget: .seconds(4)) { healthy.isRunning || !moves.endings.isEmpty })
        #expect(moves.endings.isEmpty)
        try #require(await eventually { moves.all == [Self.builtIn] })
        healthy.deliver(try block(2))
        stuck.releaseStart()
        #expect(await eventually { stuck.starts == 1 })
        stuck.deliver(try block(9))
        #expect(await eventually { stuck.stops == 1 })
        healthy.deliver(try block(3))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(moves.all == [Self.builtIn])
        #expect(healthy.starts == 1)
    }

    // ADR 0003 D236
    @Test func aSecondMicrophoneThatHangsEndsTheTakeWithItsWords() async throws {
        let (first, last) = (ScriptedSource(), ScriptedSource())
        let stuck = [ScriptedSource(holdsStart: true), ScriptedSource(holdsStart: true)]
        defer { for source in stuck { source.releaseStart() } }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [
                Self.desk.id: first, Self.travel.id: stuck[0], Self.mixer.id: stuck[1],
                Self.builtIn.id: last,
            ], next: [Self.desk, Self.travel, Self.mixer, Self.builtIn], clock: clock,
            now: host(17))
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { stuck[0].entered == 1 })
        try #require(await waits(capture, on: clock))
        try #require(await clock.run(budget: .seconds(4)) { stuck[1].entered == 1 })
        try #require(await waits(capture, on: clock))
        #expect(await clock.run(budget: .seconds(4)) { !moves.endings.isEmpty })
        #expect(moves.endings == [.ended(.deviceGone(Self.desk), heard: true)])
        #expect(await capture.stop() == CaptureSummary(device: Self.desk, missedWords: true))
        #expect(await numbers(stream) == [1])
        for source in stuck { source.releaseStart() }
        #expect(await eventually { stuck.allSatisfy { $0.stops == 1 } })
        #expect(last.starts == 0)
    }

    // ADR 0003 D236
    @Test func aHeadsetWhoseBridgeHangsIsOpenedAlone() async throws {
        let (first, headset, bridge) = (
            ScriptedSource(), ScriptedSource(), ScriptedSource(holdsStart: true)
        )
        defer { bridge.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.headset.id: headset, Self.builtIn.id: bridge],
            next: [Self.desk, Self.headset], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { bridge.entered == 1 })
        try #require(await waits(capture, on: clock))
        try #require(await clock.run(budget: .seconds(4)) { moves.all == [Self.headset] })
        headset.deliver(try block(2, rate: 24_000))
        bridge.releaseStart()
        #expect(await eventually { bridge.stops == 1 })
        headset.deliver(try block(3, rate: 24_000))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2, 3])
        #expect(headset.starts == 1)
    }

    @Test func aHeadsetThatSendsOnlyZerosIsKeptWhenItsBridgeStaysSilent() async throws {
        let (first, headset, bridge, last) = (
            ScriptedSource(), ScriptedSource(holdsStart: true), ScriptedSource(), ScriptedSource()
        )
        defer { headset.releaseStart() }
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [
                Self.desk.id: first, Self.headset.id: headset, Self.builtIn.id: bridge,
                Self.travel.id: last,
            ], next: [Self.desk, Self.headset, Self.travel], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.headset] })
        try #require(await waits(capture, on: clock))
        await clock.advance(by: .seconds(1))
        headset.releaseStart()
        try #require(await waits(capture, on: clock))
        headset.deliver(try block(0, rate: 24_000, at: host(12)))
        #expect(await clock.run(budget: .seconds(4)) { bridge.stops == 1 })
        await settled(capture)
        headset.deliver(try block(0, rate: 24_000, at: host(13)))
        await clock.advance(by: .seconds(60))
        await settled(capture)
        headset.deliver(try block(2, rate: 24_000, at: host(13.1)))
        #expect(headset.isRunning)
        #expect(last.starts == 0)
        await capture.stop()
        #expect(await numbers(stream) == [1, 0, 2])
    }

    @Test func severalSilentMicrophonesInARowAreAllPassedOver() async throws {
        let sources = [ScriptedSource(), ScriptedSource(), ScriptedSource(), ScriptedSource()]
        let order = [Self.desk, Self.travel, Self.mixer, Self.builtIn]
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [
                order[0].id: sources[0], order[1].id: sources[1], order[2].id: sources[2],
                order[3].id: sources[3],
            ], next: order, clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        sources[0].deliver(try block(1))
        sources[0].end(.gone)
        try #require(await eventually { moves.all.count == 1 })
        for silent in 1...2 {
            try #require(await waits(capture, on: clock))
            try #require(await clock.run(budget: .seconds(4)) { moves.all.count == silent + 1 })
        }
        sources[3].deliver(try block(2))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
        #expect(moves.all == Array(order.dropFirst()))
        #expect(sources.allSatisfy { $0.stops == 1 })
    }

    @Test func aSecondLossGivesTheMicrophoneAfterItTheWholeTime() async throws {
        let (first, second, last) = (ScriptedSource(), ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        defer { clock.stop() }
        let capture = capture(
            [Self.desk.id: first, Self.travel.id: second, Self.builtIn.id: last],
            next: [Self.desk, Self.travel, Self.builtIn], clock: clock)
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.travel] })
        try #require(await waits(capture, on: clock))
        let almost = Duration.milliseconds(2900)
        await clock.advance(by: almost)
        second.end(.gone)
        try #require(await eventually { moves.all == [Self.travel, Self.builtIn] })
        try #require(await waits(capture, on: clock))
        await clock.advance(by: almost)
        await settled(capture)
        #expect(last.isRunning)
        last.deliver(try block(2))
        await capture.stop()
        #expect(await numbers(stream) == [1, 2])
        #expect(moves.endings.isEmpty)
    }

    // ADR 0003 D235
    @Test(arguments: [(0.2, false), (2.0, true)])
    func aWaitThatEndsInTheReleaseTailCountsOnlyWhatCameBeforeTheRelease(
        silence: Double, missedWords: Bool
    ) async throws {
        let (first, silent) = (ScriptedSource(), ScriptedSource())
        let clock = TestClock()
        defer { clock.stop() }
        let time = Mutex(host(10.2 + silence))
        let capture = MicrophoneCapture(
            open: { $0 == Self.desk ? first : silent }, bridge: { _ in nil },
            authorization: { .authorized },
            next: { _, left in left.contains(Self.travel.uid) ? nil : Self.travel },
            tail: { _ in .fixed(.seconds(20)) }, clock: clock, hostTime: { time.withLock { $0 } })
        let moves = Moves()
        let stream = try await start(capture, on: Self.desk, moves: moves)
        first.deliver(try block(1))
        first.end(.gone)
        try #require(await eventually { moves.all == [Self.travel] })
        try #require(await waits(capture, on: clock))
        let stopped = Tally()
        let stopping = Task {
            defer { stopped.add() }
            return await capture.stop()
        }
        try #require(await waits(capture, for: .milliseconds(5), on: clock))
        time.withLock { $0 += host(5) }
        await clock.advance(by: .seconds(3))
        try #require(await eventually { !moves.endings.isEmpty })
        try #require(await clock.run { stopped.value == 1 })
        #expect(
            await stopping.value == CaptureSummary(device: Self.desk, missedWords: missedWords))
        #expect(moves.endings == [.ended(.deviceGone(Self.travel), heard: true)])
        #expect(await numbers(stream) == [1])
    }
}
