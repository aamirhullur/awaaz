import AVFAudio
import CoreAudio
import Synchronization
import os

// ADR 0003 D53
final class DeviceInput: Sendable {
    // ADR 0003 D54
    let format: AVAudioFormat
    let device: AudioDeviceID
    // ADR 0003 D55
    private let latency: UInt64
    // ADR 0003 D233
    private let opened: Watcher.Condition?
    private let splitOnHostClockBreak: Bool
    private let ring: CycleRing
    private let running = Mutex<Running?>(nil)

    enum Ending: Sendable {
        // ADR 0003 D56
        case gone
        // ADR 0003 D57
        case formatChanged
    }

    private struct Running: @unchecked Sendable {
        let procID: AudioDeviceIOProcID
        let consumer: Consumer
        let watcher: Watcher
    }

    init(
        device: AudioDeviceID, splitOnHostClockBreak: Bool = false, checksStart: Bool = true
    ) throws(CaptureError) {
        let opened = checksStart ? Watcher.condition(of: device) : nil
        guard
            let stream = AudioProperty.value(
                kAudioDevicePropertyStreamFormat, of: device,
                initial: AudioStreamBasicDescription(), scope: kAudioObjectPropertyScopeInput),
            let format = Self.format(for: stream)
        else {
            throw .engineFailed("input format of device \(device) unavailable")
        }
        self.device = device
        self.format = format
        self.opened = opened
        self.splitOnHostClockBreak = splitOnHostClockBreak
        latency = AVAudioTime.hostTime(
            forSeconds: Double(Self.latencyFrames(of: device)) / stream.mSampleRate)
        ring = CycleRing(
            channels: Int(stream.mChannelsPerFrame),
            maximumFrames: max(
                Int(Self.frames(kAudioDevicePropertyBufferFrameSize, of: device) ?? 512) * 2, 2048))
    }

    deinit {
        stop()
    }

    // ADR 0003 D54
    static func format(for stream: AudioStreamBasicDescription) -> AVAudioFormat? {
        guard stream.mSampleRate > 0, stream.mChannelsPerFrame > 0,
            stream.mFormatID == kAudioFormatLinearPCM,
            stream.mFormatFlags & kAudioFormatFlagIsFloat != 0, stream.mBitsPerChannel == 32
        else { return nil }
        return AVAudioFormat(
            standardFormatWithSampleRate: stream.mSampleRate,
            channels: min(stream.mChannelsPerFrame, 2))
    }

    // ADR 0003 D58
    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (Ending) -> Void = { _ in }
    ) throws(CaptureError) {
        let ring = ring
        var procID: AudioDeviceIOProcID?
        var status = AudioDeviceCreateIOProcIDWithBlock(&procID, device, nil) {
            _, input, inputTime, _, _ in
            ring.write(input, at: inputTime.pointee)
        }
        guard status == noErr, let procID else {
            throw .engineFailed("I/O proc for device \(device) not created (\(status))")
        }
        let consumer = Consumer(
            ring: ring,
            assembler: ChunkAssembler(format: format, splitOnHostClockBreak: splitOnHostClockBreak),
            latency: latency, sink: sink)
        status = AudioDeviceStart(device, procID)
        guard status == noErr else {
            AudioDeviceDestroyIOProcID(device, procID)
            // ADR 0003 D59
            consumer.finish()
            throw .engineFailed("device \(device) did not start (\(status))")
        }
        // ADR 0003 D233
        running.withLock {
            $0 = Running(
                procID: procID, consumer: consumer,
                watcher: Watcher(
                    device: device, rate: format.sampleRate, opened: opened, ended: ended))
        }
    }

    // ADR 0003 D60
    func stop() {
        // ADR 0003 D61
        if Thread.isMainThread {
            Log.audio.fault("an input was stopped on the main thread, which it can block")
        }
        guard
            let stopped = running.withLock({ running in
                defer { running = nil }
                return running
            })
        else { return }
        // ADR 0003 D232
        stopped.consumer.flush()
        stopped.watcher.cancel()
        AudioDeviceStop(device, stopped.procID)
        AudioDeviceDestroyIOProcID(device, stopped.procID)
        stopped.consumer.finish()
        let dropped = ring.dropped
        if dropped > 0 {
            Log.audio.error("device \(self.device) dropped \(dropped) I/O cycles")
        }
    }

    private static func frames(
        _ selector: AudioObjectPropertySelector, of device: AudioDeviceID
    ) -> UInt32? {
        AudioProperty.number(selector, of: device, scope: kAudioObjectPropertyScopeInput)
    }

    private static func latencyFrames(of device: AudioDeviceID) -> UInt32 {
        let stream = AudioProperty.objects(
            kAudioDevicePropertyStreams, of: device, scope: kAudioObjectPropertyScopeInput
        ).first
        let ofStream = stream.flatMap { AudioProperty.number(kAudioStreamPropertyLatency, of: $0) }
        return (frames(kAudioDevicePropertyLatency, of: device) ?? 0)
            + (frames(kAudioDevicePropertySafetyOffset, of: device) ?? 0) + (ofStream ?? 0)
    }
}

final class Watcher: Sendable {
    private let device: AudioDeviceID
    private let queue = DispatchQueue(label: "com.razah.awaaz.audio.input.watch")
    private let fired = Flag()
    private let listener: AudioProperty.Listener
    private static let selectors = [
        kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyNominalSampleRate,
    ]

    struct Condition: Sendable {
        let isAlive: Bool
        let rate: Double?

        func ending(since before: Condition) -> DeviceInput.Ending? {
            if before.isAlive, !isAlive { return .gone }
            guard let old = before.rate, let rate, rate != old else { return nil }
            return .formatChanged
        }
    }

    init(
        device: AudioDeviceID, rate: Double, opened: Condition?,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) {
        self.device = device
        let fired = fired
        let look: @Sendable (Condition) -> Void = { before in
            let ending = Watcher.condition(of: device).ending(since: before)
            guard let ending, !fired.raise() else { return }
            ended(ending)
        }
        listener = { _, _ in look(Condition(isAlive: true, rate: rate)) }
        for selector in Self.selectors {
            _ = AudioProperty.listen(
                to: AudioProperty.address(selector), of: device, on: queue, listener)
        }
        // ADR 0003 D233
        if let opened {
            queue.async { look(opened) }
        }
    }

    static func condition(of device: AudioDeviceID) -> Condition {
        // ADR 0003 D231
        Condition(
            isAlive: AudioProperty.isSet(kAudioDevicePropertyDeviceIsAlive, of: device),
            rate: AudioProperty.value(
                kAudioDevicePropertyNominalSampleRate, of: device, initial: Float64(0)))
    }

    // ADR 0003 D62
    func cancel() {
        _ = fired.raise()
        for selector in Self.selectors {
            AudioProperty.unlisten(
                to: AudioProperty.address(selector), of: device, on: queue, listener)
        }
    }
}

private final class Flag: Sendable {
    private let value = Atomic<Bool>(false)

    func raise() -> Bool {
        value.exchange(true, ordering: .relaxed)
    }
}

// ADR 0003 D63
final class Consumer: @unchecked Sendable {
    private let ring: CycleRing
    private let latency: UInt64
    private let sink: @Sendable (CapturedBuffer) -> Void
    private let stopping = Atomic<Bool>(false)
    private let flushing = Atomic<Bool>(false)
    private let exited = DispatchSemaphore(value: 0)
    // ADR 0003 D64
    private var assembler: ChunkAssembler

    init(
        ring: CycleRing, assembler: ChunkAssembler, latency: UInt64,
        sink: @escaping @Sendable (CapturedBuffer) -> Void
    ) {
        self.ring = ring
        self.assembler = assembler
        self.latency = latency
        self.sink = sink
        let thread = Thread { [self] in run() }
        thread.name = "com.razah.awaaz.audio.input"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    // ADR 0003 D232
    func flush() {
        flushing.store(true, ordering: .releasing)
        ring.wake()
    }

    // ADR 0003 D65
    func finish() {
        stopping.store(true, ordering: .releasing)
        ring.wake()
        exited.wait()
    }

    private func run() {
        while !stopping.load(ordering: .acquiring) {
            ring.wait()
            let flushes = flushing.exchange(false, ordering: .acquiring)
            drain()
            if flushes { sendPartial() }
        }
        drain()
        sendPartial()
        exited.signal()
    }

    private func sendPartial() {
        if let partial = assembler.take() {
            send(partial)
        }
    }

    private func drain() {
        ring.drain { samples, cycle in
            for chunk in assembler.append(
                samples, frames: cycle.frames, channels: cycle.channels,
                sampleTime: cycle.sampleTime, hostTime: cycle.hostTime)
            {
                send(chunk)
            }
        }
    }

    private func send(_ chunk: ChunkAssembler.Chunk) {
        let time =
            chunk.hostTime.map { AVAudioTime(hostTime: $0 > latency ? $0 - latency : $0) }
            ?? AVAudioTime(sampleTime: 0, atRate: chunk.buffer.format.sampleRate)
        sink(
            CapturedBuffer(
                buffer: chunk.buffer, time: time, level: AudioLevel(measuring: chunk.buffer)))
    }
}

// ADR 0003 D66
final class CycleRing: @unchecked Sendable {
    struct Cycle {
        var frames = 0
        var channels = 0
        var sampleTime: Float64 = 0
        var hostTime: UInt64?
    }

    private static let slots = 64
    private let slotSamples: Int
    private let samples: UnsafeMutablePointer<Float>
    private let cycles: UnsafeMutablePointer<Cycle>
    private let written = Atomic<Int>(0)
    private let read = Atomic<Int>(0)
    private let droppedCycles = Atomic<Int>(0)
    private let signal = DispatchSemaphore(value: 0)

    init(channels: Int, maximumFrames: Int) {
        slotSamples = channels * maximumFrames
        samples = .allocate(capacity: Self.slots * slotSamples)
        cycles = .allocate(capacity: Self.slots)
        cycles.initialize(repeating: Cycle(), count: Self.slots)
    }

    deinit {
        samples.deallocate()
        cycles.deinitialize(count: Self.slots)
        cycles.deallocate()
    }

    var dropped: Int { droppedCycles.load(ordering: .relaxed) }

    // ADR 0003 D67
    func write(_ input: UnsafePointer<AudioBufferList>, at time: AudioTimeStamp) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let data = first.mData, first.mNumberChannels > 0 else {
            return
        }
        let channels = Int(first.mNumberChannels)
        let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        let index = written.load(ordering: .relaxed)
        guard index - read.load(ordering: .acquiring) < Self.slots, count <= slotSamples else {
            droppedCycles.add(1, ordering: .relaxed)
            return
        }
        let slot = index % Self.slots
        (samples + slot * slotSamples).update(
            from: data.assumingMemoryBound(to: Float.self), count: count)
        cycles[slot] = Cycle(
            frames: count / channels, channels: channels,
            sampleTime: time.mFlags.contains(.sampleTimeValid) ? time.mSampleTime : .nan,
            hostTime: time.mFlags.contains(.hostTimeValid) ? time.mHostTime : nil)
        written.store(index + 1, ordering: .releasing)
        signal.signal()
    }

    // ADR 0003 D68
    func drain(_ body: (UnsafePointer<Float>, Cycle) -> Void) {
        var index = read.load(ordering: .relaxed)
        let end = written.load(ordering: .acquiring)
        while index < end {
            let slot = index % Self.slots
            body(samples + slot * slotSamples, cycles[slot])
            index += 1
            read.store(index, ordering: .releasing)
        }
    }

    func wait() {
        _ = signal.wait(timeout: .now() + .milliseconds(50))
    }

    func wake() {
        signal.signal()
    }
}
