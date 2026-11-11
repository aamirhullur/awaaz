import AVFAudio
import CoreAudio
import Synchronization
import os

/// Captures one input device straight from the HAL in 20 ms buffers, with no `AVAudioEngine`.
///
/// A new engine binds its input node to the system default before it can be pointed at another
/// device. With AirPods as the default that wakes their microphone, costs over a second and
/// posts a configuration change; this opens the one device asked for and nothing else, in about
/// the time the device takes to start.
///
/// The I/O proc runs on the HAL's real-time thread, so it only copies each cycle into a ring
/// allocated up front. A thread of its own drains the ring, builds the buffers (`ChunkAssembler`)
/// and hands them to the sink. Host times are moved back by the device's input latency and
/// safety offset, to when the sound reached the microphone, so two devices cut on host time
/// line up.
final class DeviceInput: Sendable {
    /// The format buffers go out in: Float32, deinterleaved, at the device's rate.
    let format: AVAudioFormat
    let device: AudioDeviceID
    /// Host ticks between the sound reaching the microphone and the I/O proc's input time.
    private let latency: UInt64
    private let ring: CycleRing
    private let running = Mutex<Running?>(nil)

    /// Why a device stopped delivering on its own.
    enum Ending: Sendable {
        /// Unplugged, or out of range.
        case gone
        /// Its sample rate changed, as a Bluetooth headset's does entering its call profile; a
        /// new input on the same device reads the new format.
        case formatChanged
    }

    private struct Running: @unchecked Sendable {
        let procID: AudioDeviceIOProcID
        let consumer: Consumer
        let watcher: Watcher
    }

    /// Reads the device's input format and latency; throws for a device with no Float32 input.
    init(device: AudioDeviceID) throws(CaptureError) {
        guard let stream = Self.inputFormat(of: device), stream.mSampleRate > 0,
            stream.mChannelsPerFrame > 0, stream.mFormatID == kAudioFormatLinearPCM,
            stream.mFormatFlags & kAudioFormatFlagIsFloat != 0, stream.mBitsPerChannel == 32,
            let format = AVAudioFormat(
                standardFormatWithSampleRate: stream.mSampleRate,
                channels: stream.mChannelsPerFrame)
        else {
            throw .engineFailed("input format of device \(device) unavailable")
        }
        self.device = device
        self.format = format
        let frames = Self.latencyFrames(of: device)
        latency = AVAudioTime.hostTime(forSeconds: Double(frames) / stream.mSampleRate)
        ring = CycleRing(
            channels: Int(stream.mChannelsPerFrame),
            maximumFrames: max(Self.bufferFrames(of: device) * 2, 2048))
    }

    deinit {
        stop()
    }

    /// Starts the device, delivering buffers to `sink` on the input's own thread until `stop`.
    /// `ended` is told, once and off the audio threads, if the device stops on its own first.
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
            ring: ring, assembler: ChunkAssembler(format: format), latency: latency, sink: sink)
        status = AudioDeviceStart(device, procID)
        guard status == noErr else {
            AudioDeviceDestroyIOProcID(device, procID)
            // The consumer's thread started with it and nothing else holds it: left alone it
            // would wake on the ring for the life of the process.
            consumer.finish()
            throw .engineFailed("device \(device) did not start (\(status))")
        }
        let watcher = Watcher(device: device, rate: format.sampleRate, ended: ended)
        running.withLock { $0 = Running(procID: procID, consumer: consumer, watcher: watcher) }
    }

    /// Stops the device and returns once every buffer it captured, the last partial one too,
    /// has reached the sink. Safe from any thread, and a no-op when not running.
    func stop() {
        // It waits for the consumer thread, so on the main thread it would freeze the app for
        // as long as the consumer is stuck. BlockingCallsTests keeps the callers off it; this
        // says so in the log should one slip through.
        if Thread.isMainThread {
            Log.audio.fault("an input was stopped on the main thread, which it can block")
        }
        guard
            let stopped = running.withLock({ running in
                defer { running = nil }
                return running
            })
        else { return }
        stopped.watcher.cancel()
        AudioDeviceStop(device, stopped.procID)
        AudioDeviceDestroyIOProcID(device, stopped.procID)
        stopped.consumer.finish()
        let dropped = ring.dropped
        if dropped > 0 {
            Log.audio.error("device \(self.device) dropped \(dropped) I/O cycles")
        }
    }

    // MARK: Device properties

    private static func inputFormat(of device: AudioDeviceID) -> AudioStreamBasicDescription? {
        var stream = AudioStreamBasicDescription()
        return property(kAudioDevicePropertyStreamFormat, of: device, into: &stream)
            ? stream : nil
    }

    private static func bufferFrames(of device: AudioDeviceID) -> Int {
        var frames: UInt32 = 0
        return property(kAudioDevicePropertyBufferFrameSize, of: device, into: &frames)
            ? Int(frames) : 512
    }

    /// The device's input latency and safety offset, and its first input stream's latency.
    private static func latencyFrames(of device: AudioDeviceID) -> UInt32 {
        var latency: UInt32 = 0
        var safety: UInt32 = 0
        _ = property(kAudioDevicePropertyLatency, of: device, into: &latency)
        _ = property(kAudioDevicePropertySafetyOffset, of: device, into: &safety)
        return latency + safety + streamLatency(of: device)
    }

    private static func streamLatency(of device: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
            size >= UInt32(MemoryLayout<AudioStreamID>.size)
        else { return 0 }
        var stream = AudioStreamID(0)
        size = UInt32(MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &stream) == noErr
        else { return 0 }
        var latency: UInt32 = 0
        var latencyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioStreamPropertyLatency, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(stream, &latencyAddress, 0, nil, &size, &latency)
            == noErr ? latency : 0
    }

    private static func property<Value: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, of device: AudioDeviceID, into value: inout Value
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
    }
}

/// Watches a running device for leaving or changing rate, and says so once.
private final class Watcher: @unchecked Sendable {
    private let device: AudioDeviceID
    private let queue = DispatchQueue(label: "com.razah.awaaz.audio.input.watch")
    private let fired = Flag()
    private let listener: AudioObjectPropertyListenerBlock
    private static let selectors = [
        kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyNominalSampleRate,
    ]

    init(
        device: AudioDeviceID, rate: Double,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) {
        self.device = device
        let fired = fired
        listener = { _, _ in
            var alive: UInt32 = 1
            var nominal: Float64 = rate
            _ = Watcher.read(kAudioDevicePropertyDeviceIsAlive, of: device, into: &alive)
            _ = Watcher.read(kAudioDevicePropertyNominalSampleRate, of: device, into: &nominal)
            let ending: DeviceInput.Ending? =
                alive == 0 ? .gone : nominal != rate ? .formatChanged : nil
            guard let ending, !fired.raise() else { return }
            ended(ending)
        }
        for selector in Self.selectors {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(device, &address, queue, listener)
        }
    }

    /// Removes the listeners; nothing is said after this returns.
    func cancel() {
        _ = fired.raise()
        for selector in Self.selectors {
            var address = Self.address(selector)
            AudioObjectRemovePropertyListenerBlock(device, &address, queue, listener)
        }
    }

    private static func address(
        _ selector: AudioObjectPropertySelector
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, of device: AudioDeviceID, into value: inout Value
    ) -> Bool {
        var address = address(selector)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
    }
}

/// A flag raised once, from any thread.
private final class Flag: Sendable {
    private let value = Atomic<Bool>(false)

    /// Raises the flag and returns whether it was already up.
    func raise() -> Bool {
        value.exchange(true, ordering: .relaxed)
    }
}

/// The thread that drains a device's ring into buffers for its sink.
private final class Consumer: @unchecked Sendable {
    private let ring: CycleRing
    private let latency: UInt64
    private let sink: @Sendable (CapturedBuffer) -> Void
    private let stopping = Atomic<Bool>(false)
    private let exited = DispatchSemaphore(value: 0)
    // Touched only on the consumer's thread, which is what makes the unchecked conformance sound.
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

    /// Ends the thread once the ring is drained and the last partial buffer is out.
    func finish() {
        stopping.store(true, ordering: .releasing)
        ring.wake()
        exited.wait()
    }

    private func run() {
        while !stopping.load(ordering: .acquiring) {
            ring.wait()
            drain()
        }
        drain()
        if let last = assembler.take() {
            send(last)
        }
        exited.signal()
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

/// A single producer, single consumer ring of I/O cycles, allocated up front: the I/O proc
/// writes without locking or allocating, the consumer reads behind it.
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

    /// Cycles the consumer fell too far behind to keep.
    var dropped: Int { droppedCycles.load(ordering: .relaxed) }

    /// On the I/O thread: copies the first input buffer of one cycle.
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

    /// On the consumer: hands every cycle written so far to `body`, oldest first.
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
