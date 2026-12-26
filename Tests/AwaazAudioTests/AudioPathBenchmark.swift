import AVFAudio
import AwaazTestSupport
import CoreAudio
import Foundation
import Synchronization
import Testing

@testable import AwaazAudio

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct AudioPathBenchmark {
    static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    static func cpu() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

    static func ms(_ nanoseconds: UInt64) -> String {
        String(format: "%.3f ms", Double(nanoseconds) / 1e6)
    }

    static func show(_ name: String, runs: Int, _ body: () -> Void) {
        var times: [UInt64] = []
        for _ in 0..<runs {
            let began = now()
            body()
            times.append(now() - began)
        }
        let first = times[0]
        times.sort()
        print(
            "BENCH \(name): median \(ms(times[times.count / 2])) worst \(ms(times[times.count - 1])) first \(ms(first)) n \(runs)"
        )
    }

    private static func makeAggregate(_ index: Int, over uid: String?) -> AudioObjectID? {
        var description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Bench Input \(index)",
            kAudioAggregateDeviceUIDKey: "bench-input-\(index)-\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
        ]
        if let uid {
            description[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        var device = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &device)
        guard status == noErr else {
            print("BENCH aggregate \(index) not made: \(AudioProperty.describe(status))")
            return nil
        }
        return device
    }

    private static func allDevices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(HAL.system, &address, 0, nil, &size)
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / 4)
        AudioObjectGetPropertyData(HAL.system, &address, 0, nil, &size, &ids)
        return ids
    }

    private static func staysBusy(_ body: () -> Void) {
        let stopping = Atomic<Bool>(false)
        let reads = Atomic<Int>(0)
        let done = DispatchGroup()
        withoutActuallyEscaping({ @Sendable in
            while !stopping.load(ordering: .acquiring) {
                _ = OtherAudioMuter.processes()
                reads.add(1, ordering: .relaxed)
            }
        }) { work in
            DispatchQueue.global(qos: .userInitiated).async(group: done, execute: work)
            body()
            stopping.store(true, ordering: .releasing)
            done.wait()
        }
        print("BENCH process reads running meanwhile: \(reads.load(ordering: .relaxed))")
    }

    @Test func a_deviceList() {
        let inputs = AudioDevices.inputs()
        print(
            "BENCH machine: \(Self.allDevices().count) devices, \(inputs.count) inputs \(inputs.map { "\($0.name) \($0.transport)" }), \(OtherAudioMuter.processes().count) audio processes"
        )
        var made: [AudioObjectID] = []
        defer { for device in made { AudioHardwareDestroyAggregateDevice(device) } }
        let uid = inputs.first?.uid
        for target in [0, 1, 10, 50, 100] {
            while made.count < target {
                guard let device = Self.makeAggregate(made.count, over: uid) else { return }
                made.append(device)
            }
            let list = AudioDevices.inputs()
            let label = "devices \(Self.allDevices().count), inputs \(list.count)"
            Self.show("pick as a press does, \(label)", runs: 60) {
                _ = AudioDevices.pick(priority: ["missing"])
            }
            Self.show("pick from a list already held, \(label)", runs: 60) {
                _ = AudioDevices.pick(priority: ["missing"], from: list, lidClosed: false)
            }
            Self.show("input ids and running state, \(label)", runs: 30) {
                _ = HAL.live.inputDevices()
            }
        }
        Self.staysBusy {
            Self.show("pick as a press does, 100 extra, process reads beside", runs: 60) {
                _ = AudioDevices.pick(priority: ["missing"])
            }
        }
        Self.show("lid closed", runs: 60) { _ = AudioDevices.isLidClosed }
        Self.show("output in use and route", runs: 60) {
            _ = OtherAudioMuter.outputInUse()
            _ = OtherAudioMuter.route()
        }
    }

    private static func objects() -> [AudioObjectID] {
        OtherAudioMuter.processes().map(\.object)
    }

    @Test func b_processList() {
        let objects = Self.objects()
        Self.show("read every process, \(objects.count)", runs: 200) {
            _ = OtherAudioMuter.processes()
        }
        Self.show("read only what changes, \(objects.count)", runs: 200) {
            for object in objects {
                _ = AudioProperty.value(
                    kAudioProcessPropertyIsRunningInput, of: object, initial: UInt32(0))
                _ = AudioProperty.value(
                    kAudioProcessPropertyIsRunningOutput, of: object, initial: UInt32(0))
            }
        }
        Self.show("pid and bundle id, \(objects.count)", runs: 200) {
            for object in objects {
                _ = AudioProperty.value(kAudioProcessPropertyPID, of: object, initial: pid_t(-1))
                _ = AudioProperty.value(
                    kAudioProcessPropertyBundleID, of: object,
                    initial: Unmanaged<CFString>?.none)??.takeRetainedValue()
            }
        }
        let pids = OtherAudioMuter.processes().map(\.pid)
        Self.show("executable path and app bundle, \(pids.count)", runs: 200) {
            for pid in pids {
                _ = OtherAudioMuter.executablePath(of: pid)
                    .flatMap(OtherAudioMuter.appPath(ofExecutable:))
                    .flatMap { Bundle(url: URL(filePath: $0))?.bundleIdentifier }
            }
        }
    }

    private static func cycle(channels: Int) -> [Float] {
        (0..<480 * channels).map { 0.3 * Float(sin(Double($0 / channels) * 0.0576)) }
    }

    private static func capture(seconds: Int, channels: Int, meeting: Bool) throws -> [UInt64] {
        let format = try #require(
            AVAudioFormat(
                standardFormatWithSampleRate: 48_000,
                channels: AVAudioChannelCount(min(channels, 2))))
        let samples = cycle(channels: channels)
        var assembler = ChunkAssembler(format: format, splitOnHostClockBreak: meeting)
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream(
            bufferingPolicy: .bufferingNewest(320))
        let output = CaptureStream(into: continuation, meetingTrack: meeting)
        let base = AVAudioTime.hostTime(forSeconds: 100)
        var split: [UInt64] = [0, 0, 0, 0, 0]
        let minute = 6_000
        let cycles = seconds * 100
        for index in 0..<cycles {
            let began = cpu()
            let chunks = samples.withUnsafeBufferPointer {
                assembler.append(
                    $0.baseAddress!, frames: 480, channels: channels,
                    sampleTime: Double(index * 480),
                    hostTime: base + AVAudioTime.hostTime(forSeconds: Double(index) * 0.01))
            }
            let assembled = cpu()
            let captured = chunks.map {
                CapturedBuffer(
                    buffer: $0.buffer, time: AVAudioTime(hostTime: $0.hostTime ?? 0),
                    level: AudioLevel(measuring: $0.buffer))
            }
            let measured = cpu()
            for buffer in captured { output.receive(buffer, from: .microphone) }
            let sent = cpu()
            split[0] += assembled - began
            split[1] += measured - assembled
            split[2] += sent - measured
            if index < minute { split[3] += sent - began }
            if index >= cycles - minute { split[4] += sent - began }
        }
        output.finish()
        _ = stream
        return split
    }

    @Test func c_captureThread() throws {
        for (seconds, channels, meeting) in [
            (60, 1, false), (600, 1, false), (600, 2, false), (600, 18, false), (3600, 1, true),
        ] {
            let split = try Self.capture(seconds: seconds, channels: channels, meeting: meeting)
            let each = split.map { String(format: "%.1f", Double($0) / 1e3 / Double(seconds)) }
            print(
                "BENCH capture \(seconds) s, \(channels) channels\(meeting ? ", meeting" : ""): us CPU per second of audio: assemble \(each[0]) level \(each[1]) convert and stamp \(each[2]); first minute \(Self.ms(split[3])) last minute \(Self.ms(split[4]))"
            )
        }
    }

    private static func take(frames: AVAudioFrameCount, amplitude: Float) throws -> AVAudioPCMBuffer
    {
        try #require(Sine.buffer(sampleRate: 16_000, frames: frames, amplitudes: [amplitude]))
    }

    @Test func d_takePump() throws {
        let pcm = try Self.take(frames: 320, amplitude: 0.3)
        for seconds in [60, 600] {
            let url = FileManager.default.temporaryDirectory.appending(
                path: "bench-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: url) }
            let converter = try FormatConverter(from: pcm.format)
            var recorder = try TakeRecorder(url: url, sourceFormat: pcm.format)
            var bucketer = LevelBucketer(duration: 0.08)
            var values: [Float] = []
            var split: [UInt64] = [0, 0, 0]
            for _ in 0..<seconds * 50 {
                let began = Self.cpu()
                let converted = try converter.convert(pcm)
                if let data = converted.floatChannelData?[0] {
                    values.append(
                        contentsOf: UnsafeBufferPointer(
                            start: data, count: Int(converted.frameLength)))
                }
                let kept = Self.cpu()
                try recorder.append(pcm)
                let written = Self.cpu()
                _ = bucketer.add(pcm)
                split[0] += kept - began
                split[1] += written - kept
                split[2] += Self.cpu() - written
            }
            try recorder.finish()
            let each = split.map { String(format: "%.1f", Double($0) / 1e3 / Double(seconds)) }
            print(
                "BENCH take pump \(seconds) s: us CPU per second of audio: keep samples \(each[0]) m4a \(each[1]) meter \(each[2])"
            )
        }
    }

    @Test func e_meetingCutter() throws {
        let speech = try Self.take(frames: 320, amplitude: 0.3)
        let quiet = try Self.take(frames: 320, amplitude: 0.001)
        for (name, talk, pause) in [("turns", 150, 50), ("no pause", 1, 0), ("quiet", 0, 1)] {
            var cutter = PhraseCutter()
            var run = ZeroRun()
            var events = 0
            var minutes: [UInt64] = []
            let base = AVAudioTime.hostTime(forSeconds: 100)
            for minute in 0..<60 {
                let began = Self.cpu()
                for index in minute * 3000..<(minute + 1) * 3000 {
                    let pcm = index % (talk + pause) < talk ? speech : quiet
                    let time = base + AVAudioTime.hostTime(forSeconds: Double(index) * 0.02)
                    let captured = CapturedBuffer(
                        buffer: pcm, time: AVAudioTime(hostTime: time), level: .silence)
                    _ = run.add(pcm)
                    events += cutter.add(captured).count
                }
                minutes.append(Self.cpu() - began)
            }
            print(
                "BENCH meeting cutter one hour, \(name): \(Self.ms(minutes.reduce(0, +))) CPU, first minute \(Self.ms(minutes[0])) last \(Self.ms(minutes[59])), \(events) events"
            )
        }
    }

    @Test func f_startOnFakes() async throws {
        let device = AudioDevice(
            id: 3, uid: "builtin", name: "Built-in", isDefault: true, transport: .builtIn)
        let pcm = try #require(Sine.buffer(sampleRate: 48_000, frames: 960, amplitudes: [0.3]))
        let host = Mutex(AVAudioTime.hostTime(forSeconds: 100))
        for ready in [false, true] {
            let source = ScriptedSource()
            let capture = MicrophoneCapture(
                open: { _ throws(CaptureError) in source }, bridge: { _ in nil },
                authorization: { .authorized }, hostTime: { host.withLock { $0 } })
            func deliver() {
                let time = host.withLock { value -> UInt64 in
                    defer { value += AVAudioTime.hostTime(forSeconds: 0.02) }
                    return value
                }
                source.deliver(
                    CapturedBuffer(
                        buffer: pcm, time: AVAudioTime(hostTime: time),
                        level: AudioLevel(measuring: pcm)))
            }
            var times: [UInt64] = []
            for _ in 0..<100 {
                if ready {
                    await capture.keepReady(on: device)
                    for _ in 0..<60 { deliver() }
                }
                let pressed = host.withLock { $0 }
                let began = Self.now()
                let stream = try await capture.start(device: device, from: pressed)
                if !ready { deliver() }
                deliver()
                var iterator = stream.makeAsyncIterator()
                _ = await iterator.next()
                times.append(Self.now() - began)
                await capture.stop()
            }
            times.sort()
            print(
                "BENCH start to first buffer on fakes, ready \(ready): median \(Self.ms(times[50])) worst \(Self.ms(times[99]))"
            )
            if ready {
                await capture.keepReady(on: device)
                let began = Self.cpu()
                for _ in 0..<15_000 { deliver() }
                print("BENCH ready microphone, 5 minutes idle: \(Self.ms(Self.cpu() - began)) CPU")
                await capture.keepReady(on: nil)
            }
        }
    }

    private final class Reads: Sendable {
        private let times = Mutex<[UInt64]>([])
        func add(_ time: UInt64) { times.withLock { $0.append(time) } }
        func take() -> [UInt64] {
            times.withLock { times in
                defer { times = [] }
                return times
            }
        }
    }

    private static func realTake(on device: AudioDevice, reads: Reads, notices: Reads) {
        let muter = OtherAudioMuter()
        for round in 0..<6 {
            _ = reads.take()
            _ = notices.take()
            let first = DispatchSemaphore(value: 0)
            let began = now()
            do {
                let input = try DeviceInput(device: device.id)
                let opened = now()
                try input.start(into: { _ in first.signal() })
                let started = now()
                let heard = first.wait(timeout: .now() + 3) == .success
                let sounded = now()
                if round % 2 == 1 { muter.prepare() }
                usleep(2_500_000)
                let stopping = now()
                input.stop()
                let stopped = now()
                usleep(1_500_000)
                let seen = reads.take()
                print(
                    "BENCH real take \(round)\(round % 2 == 1 ? ", with a tap" : ""): open \(ms(opened - began)) start \(ms(started - opened)) first buffer \(heard ? ms(sounded - started) : "never") stop \(ms(stopped - stopping)); process reads \(seen.count) costing \(ms(seen.reduce(0, +))), device notices \(notices.take().count)"
                )
            } catch {
                print("BENCH real take failed: \(error)")
                return
            }
        }
    }

    @Test func g_realTake() async {
        guard let device = AudioDevices.pick(priority: []) else {
            print("BENCH no input device, no real take")
            return
        }
        let reads = Reads()
        let notices = Reads()
        var hal = HAL.live
        hal.processes = {
            let began = Self.now()
            defer { reads.add(Self.now() - began) }
            return OtherAudioMuter.processes()
        }
        let use = InputUse(ownPID: 0, hal: hal, isRunning: { _ in false })
        let watching = Task { for await _ in use.changes() {} }
        let following = Task { for await _ in AudioDevices().changes() { notices.add(0) } }
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            usleep(1_000_000)
            print("BENCH watch start: \(reads.take().count) process reads")
            Self.realTake(on: device, reads: reads, notices: notices)
            done.signal()
        }
        let finished = await withCheckedContinuation { (told: CheckedContinuation<Bool, Never>) in
            Thread.detachNewThread {
                told.resume(returning: done.wait(timeout: .now() + 60) == .success)
            }
        }
        print("BENCH real takes finished: \(finished)")
        watching.cancel()
        following.cancel()
    }
}
