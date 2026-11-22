import AVFoundation
import Synchronization
import os

// ADR 0003 D70
protocol CaptureSource: Sendable {
    // ADR 0003 D71
    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError)
    // ADR 0003 D72
    func stop()
}

extension DeviceInput: CaptureSource {}

/// Captures a take from one input device, opened straight from the HAL (`DeviceInput`), and
/// streams it as `CaptureStream` makes it: 16 kHz mono on one timeline. Nothing here runs on the
/// main thread.
///
/// The microphone can be kept ready between takes (`keepReady(on:)`): it stays open into the
/// last second of audio, and a take on it begins `preRoll` before its key went down, then hears
/// on live. A first word spoken with the press was cut when the take opened the microphone at
/// the press, and Hex measured a take with 450 ms kept from before the press keeping its first
/// word even when the voice began 300 ms early.
/// The cost is the microphone indicator, on while the app runs. A Bluetooth headset is never
/// kept ready: holding it open holds it in its call profile, which degrades its playback too.
/// Without a ready microphone nothing is open between takes.
///
/// A take on a Bluetooth headset also opens the Mac's microphone as a bridge, which carries the
/// take for the half second the headset spends switching to its call profile and closes as
/// soon as the headset delivers audio (`BridgeHandover`). The bridge starts first and `start`
/// returns once it runs; the headset starts after it in the background.
public final class MicrophoneCapture: AudioCapturing {
    typealias Opener = @Sendable (AudioDevice) throws(CaptureError) -> any CaptureSource

    // ADR 0003 D73
    private struct Take: @unchecked Sendable {
        let id: UUID
        let device: AudioDevice
        let stream: CaptureStream
        // ADR 0003 D74
        var microphone: (any CaptureSource)?
        // ADR 0003 D75
        var bridge: (any CaptureSource)?
        // ADR 0003 D76
        let isBridged: Bool
        // ADR 0003 D77
        let isReady: Bool
        let interval: OSSignpostIntervalState
    }

    // ADR 0003 D78
    private struct Ready: @unchecked Sendable {
        let device: AudioDevice
        let source: any CaptureSource
        // ADR 0003 D79
        var ring: [CapturedBuffer] = []
        var feeding: CaptureStream?
        // ADR 0003 D80
        var backlog: [CapturedBuffer]?
        // ADR 0003 D81
        var heardThrough: UInt64 = 0
    }

    private enum Phase {
        case idle
        case starting
        case running(Take)
    }

    private struct State {
        var phase: Phase = .idle
        var failure: CaptureError?
    }

    private let state = Mutex(State())
    private let ready = Mutex<Ready?>(nil)
    private let open: Opener
    private let bridgeDevice: @Sendable (AudioDevice) -> AudioDevice?
    private let authorization: @Sendable () -> AVAuthorizationStatus
    private let tail: @Sendable (AudioDevice) -> ReleaseTail
    // ADR 0013 D100
    private let clock: any Clock<Duration>
    private let hostTime: @Sendable () -> UInt64

    public convenience init() {
        self.init(
            open: { device throws(CaptureError) in try DeviceInput(device: device.id) },
            bridge: AudioDevices.bridge(for:),
            authorization: { AVCaptureDevice.authorizationStatus(for: .audio) },
            tail: Self.tail(for:))
    }

    init(
        open: @escaping Opener, bridge: @escaping @Sendable (AudioDevice) -> AudioDevice?,
        authorization: @escaping @Sendable () -> AVAuthorizationStatus,
        tail: @escaping @Sendable (AudioDevice) -> ReleaseTail = { _ in .fixed(.zero) },
        clock: any Clock<Duration> = ContinuousClock(),
        hostTime: @escaping @Sendable () -> UInt64 = { mach_absolute_time() }
    ) {
        self.open = open
        bridgeDevice = bridge
        self.authorization = authorization
        self.tail = tail
        self.clock = clock
        self.hostTime = hostTime
    }

    // ADR 0003 D82
    static func tail(for device: AudioDevice) -> ReleaseTail {
        device.transport == .bluetooth ? .fixed(.milliseconds(450)) : Self.untilQuiet
    }

    // ADR 0003 D83
    static let untilQuiet = ReleaseTail(
        minimum: .milliseconds(80), quiet: .milliseconds(100), maximum: .milliseconds(300),
        settled: .milliseconds(300))

    // ADR 0003 D84
    static let tailGrace: Duration = .milliseconds(300)

    // ADR 0003 D85
    static let preRoll: Duration = .milliseconds(450)
    static let ringSeconds = 1.0
    static let readyStale: Duration = .milliseconds(300)

    // ADR 0003 D86
    static let streamCapacity = Int((6.4 / ChunkAssembler.bufferSeconds).rounded())

    public var failure: CaptureError? {
        state.withLock { $0.failure }
    }

    /// Checks the microphone grant without prompting and starts `device`, or the default input
    /// when nil.
    @concurrent
    public func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, from: hostTime())
    }

    @concurrent
    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: pressed, preRoll: true)
    }

    @concurrent
    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        let since = max(.zero, ContinuousClock.now - pressed)
        return try await start(
            device: device, from: hostTime() - Self.ticks(since), preRoll: preRoll)
    }

    // ADR 0003 D87
    func start(
        device: AudioDevice?, from pressed: UInt64, preRoll: Bool = true
    ) async throws -> AsyncStream<CapturedBuffer> {
        let status = authorization()
        guard status == .authorized else {
            throw CaptureError.microphoneNotAuthorized(status)
        }
        guard let device = device ?? AudioDevices.inputs().first(where: \.isDefault) else {
            throw CaptureError.engineFailed("no input device")
        }
        let reserved = state.withLock { state -> Bool in
            guard case .idle = state.phase else { return false }
            state.phase = .starting
            state.failure = nil
            return true
        }
        guard reserved else {
            throw CaptureError.alreadyRunning
        }
        do {
            let (take, stream) = try makeTake(on: device, from: pressed, preRoll: preRoll)
            state.withLock { $0.phase = .running(take) }
            if take.isReady {
                drainBacklog(into: take.stream)
            } else if take.microphone == nil {
                Task.detached(priority: .userInitiated) { [self] in
                    startHeadset(of: take)
                }
            }
            return stream
        } catch {
            state.withLock { $0.phase = .idle }
            throw error
        }
    }

    /// Stops the take's inputs once they have delivered the audio past the call that the
    /// device's tail asks for, and ends its stream once everything they captured is in it.
    /// Returns what the take ran on. A no-op returning nil when nothing is running; a stop that
    /// races a start in progress is ignored.
    @concurrent
    @discardableResult
    public func stop() async -> CaptureSummary? {
        let called = hostTime()
        let running = state.withLock { state -> (CaptureStream, ReleaseTail)? in
            guard case .running(let take) = state.phase else { return nil }
            return (take.stream, tail(take.device))
        }
        Log.audio.info(
            "capture stop asked, \(running == nil ? "nothing running" : "waiting out the tail", privacy: .public)"
        )
        if let (stream, tail) = running, tail.maximum > .zero {
            let waited = clock.stopwatch()
            while waited() < tail.maximum + Self.tailGrace {
                let heard = stream.heard
                if tail.isComplete(
                    release: called, through: heard.through, lastVoice: heard.lastVoice)
                {
                    break
                }
                try? await clock.sleep(for: .milliseconds(5))
            }
        }
        return end(with: nil)
    }

    private func makeTake(
        on device: AudioDevice, from pressed: UInt64, preRoll: Bool
    ) throws(CaptureError) -> (Take, AsyncStream<CapturedBuffer>) {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream(
            bufferingPolicy: .bufferingNewest(Self.streamCapacity))
        let id = UUID()
        if let take = readyTake(
            on: device, from: pressed, preRoll: preRoll, id: id, into: continuation)
        {
            continuation.onTermination = { [weak self] _ in
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    self?.end(with: nil, take: id)
                }
            }
            return (take, stream)
        }
        let bridgeDevice = bridgeDevice(device)
        let output = CaptureStream(into: continuation, bridged: bridgeDevice != nil) {
            [weak self] in
            self?.retireBridge(of: id)
        }
        // ADR 0003 D88
        let bridge = bridgeDevice.flatMap { startBridge(on: $0, into: output) }
        var microphone: (any CaptureSource)?
        if bridge == nil {
            do throws(CaptureError) {
                microphone = try startMicrophone(on: device, into: output)
            } catch {
                continuation.finish()
                throw error
            }
        }
        // ADR 0003 D89
        continuation.onTermination = { [weak self] _ in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.end(with: nil, take: id)
            }
        }
        let take = Take(
            id: id, device: device, stream: output, microphone: microphone, bridge: bridge,
            isBridged: bridge != nil, isReady: false, interval: Log.takes.beginInterval("capture"))
        return (take, stream)
    }

    /// Keeps `device` open between takes, so the next take on it begins before its press; nil,
    /// a Bluetooth headset, or a missing grant closes the one kept open. A no-op while a take
    /// runs: the take's end calls it again.
    @concurrent
    public func keepReady(on device: AudioDevice?) async {
        let wanted = device.flatMap {
            $0.transport == .bluetooth || authorization() != .authorized ? nil : $0
        }
        let idle = state.withLock { state -> Bool in
            if case .idle = state.phase { return true }
            return false
        }
        guard idle else { return }
        let current = ready.withLock { $0 }
        if let current, let wanted, current.device.id == wanted.id,
            !isStale(current.heardThrough)
        {
            return
        }
        closeReady()
        guard let wanted else { return }
        do throws(CaptureError) {
            let source = try open(wanted)
            ready.withLock { $0 = Ready(device: wanted, source: source) }
            try source.start(into: { [weak self] in self?.readyHeard($0) }) {
                [weak self] ending in
                self?.readyEnded(ending)
            }
            Log.audio.notice(
                "microphone kept ready transport=\(String(describing: wanted.transport), privacy: .public)"
            )
        } catch {
            ready.withLock { $0 = nil }
            Log.audio.error("microphone could not be kept ready: \(error)")
        }
    }

    private func closeReady() {
        guard
            let old = ready.withLock({ ready -> Ready? in
                defer { ready = nil }
                return ready
            })
        else { return }
        old.source.stop()
        Log.audio.info("ready microphone closed")
    }

    // ADR 0003 D90
    private func readyTake(
        on device: AudioDevice, from pressed: UInt64, preRoll: Bool = true, id: UUID,
        into continuation: AsyncStream<CapturedBuffer>.Continuation
    ) -> Take? {
        guard device.transport != .bluetooth else {
            closeReady()
            return nil
        }
        let output = CaptureStream(into: continuation)
        let cut = preRoll ? pressed - min(pressed, Self.ticks(Self.preRoll)) : pressed
        let taken = ready.withLock { ready -> Bool in
            guard var current = ready, current.device.id == device.id, current.feeding == nil,
                !isStale(current.heardThrough)
            else { return false }
            current.backlog = current.ring.filter { Self.end(of: $0) > cut }
            current.ring = []
            current.feeding = output
            ready = current
            return true
        }
        guard taken else {
            closeReady()
            return nil
        }
        Log.audio.notice("capture started on the ready microphone")
        return Take(
            id: id, device: device, stream: output, microphone: nil, bridge: nil,
            isBridged: false, isReady: true, interval: Log.takes.beginInterval("capture"))
    }

    // ADR 0003 D91
    private func drainBacklog(into stream: CaptureStream) {
        var sent = 0
        while true {
            let batch = ready.withLock { ready -> [CapturedBuffer]? in
                guard var current = ready, current.feeding === stream,
                    let backlog = current.backlog
                else { return nil }
                current.backlog = backlog.isEmpty ? nil : []
                ready = current
                return backlog.isEmpty ? nil : backlog
            }
            guard let batch else { break }
            for buffer in batch {
                stream.receive(buffer, from: .microphone)
            }
            sent += batch.count
        }
        Log.audio.info("ready microphone sent \(sent) buffers from before the take")
    }

    // ADR 0003 D92
    private func readyHeard(_ buffer: CapturedBuffer) {
        let target = ready.withLock { ready -> CaptureStream? in
            guard var current = ready else { return nil }
            defer { ready = current }
            current.heardThrough = max(current.heardThrough, Self.end(of: buffer))
            if current.backlog != nil {
                current.backlog?.append(buffer)
                return nil
            }
            if let feeding = current.feeding { return feeding }
            current.ring.append(buffer)
            let keep =
                current.heardThrough
                - min(current.heardThrough, Self.ticks(.seconds(Self.ringSeconds)))
            current.ring.removeAll { Self.end(of: $0) < keep }
            return nil
        }
        target?.receive(buffer, from: .microphone)
    }

    // ADR 0003 D93
    private func readyEnded(_ ending: DeviceInput.Ending) {
        let gone = ready.withLock { ready -> Ready? in
            defer { ready = nil }
            return ready
        }
        guard let gone else { return }
        let feeding = gone.feeding != nil
        Task.detached(priority: .userInitiated) { [self] in
            gone.source.stop()
            if feeding {
                end(
                    with: ending == .formatChanged
                        ? .configurationChanged : .deviceGone(gone.device))
            } else if ending == .formatChanged {
                await keepReady(on: gone.device)
            } else {
                Log.audio.error("the ready microphone went away")
            }
        }
    }

    private static func end(of buffer: CapturedBuffer) -> UInt64 {
        let seconds = Double(buffer.buffer.frameLength) / buffer.buffer.format.sampleRate
        return buffer.time.hostTime + AVAudioTime.hostTime(forSeconds: seconds)
    }

    private static func ticks(_ duration: Duration) -> UInt64 {
        let parts = duration.components
        return AVAudioTime.hostTime(
            forSeconds: Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
    }

    private func isStale(_ heardThrough: UInt64) -> Bool {
        let now = hostTime()
        return now > heardThrough && now - heardThrough > Self.ticks(Self.readyStale)
    }

    private func startMicrophone(
        on device: AudioDevice, into output: CaptureStream
    ) throws(CaptureError) -> any CaptureSource {
        let started = ContinuousClock.now
        let source = try open(device)
        try source.start(into: { output.receive($0, from: .microphone) }) {
            [weak self] ending in
            self?.microphoneEnded(on: device, ending: ending)
        }
        Log.audio.notice(
            "capture started transport=\(String(describing: device.transport), privacy: .public) in \(ContinuousClock.now - started, privacy: .public)"
        )
        return source
    }

    // ADR 0003 D94
    private func startBridge(
        on device: AudioDevice, into output: CaptureStream
    ) -> (any CaptureSource)? {
        let started = ContinuousClock.now
        do throws(CaptureError) {
            let source = try open(device)
            try source.start(into: { output.receive($0, from: .bridge) }) { _ in }
            Log.audio.notice(
                "bridge started in \(ContinuousClock.now - started, privacy: .public)")
            return source
        } catch {
            Log.audio.error("bridge not started, the take runs on the headset alone: \(error)")
            return nil
        }
    }

    // ADR 0003 D95
    private func startHeadset(of take: Take) {
        let microphone: any CaptureSource
        do {
            microphone = try startMicrophone(on: take.device, into: take.stream)
        } catch {
            Log.audio.error("headset did not start, the bridge carries the take: \(error)")
            return
        }
        _ = adopt(microphone, into: take.id)
    }

    // ADR 0003 D96
    private func microphoneEnded(on device: AudioDevice, ending: DeviceInput.Ending) {
        guard ending == .formatChanged else {
            Log.audio.error("the microphone went away mid-take")
            end(with: .deviceGone(device))
            return
        }
        let replaced = state.withLock { state -> (Take, any CaptureSource)? in
            guard case .running(var take) = state.phase, let old = take.microphone else {
                return nil
            }
            take.microphone = nil
            state.phase = .running(take)
            return (take, old)
        }
        guard let (take, old) = replaced else { return }
        Task.detached(priority: .userInitiated) { [self] in
            old.stop()
            do {
                let microphone = try startMicrophone(on: take.device, into: take.stream)
                if adopt(microphone, into: take.id) {
                    Log.audio.notice("capture restarted on the microphone's new format")
                }
            } catch {
                Log.audio.error("restart on the microphone's new format failed: \(error)")
                end(with: .configurationChanged)
            }
        }
    }

    // ADR 0003 D97
    private func adopt(_ microphone: any CaptureSource, into id: UUID) -> Bool {
        let adopted = state.withLock { state -> Bool in
            guard case .running(var take) = state.phase, take.id == id else { return false }
            take.microphone = microphone
            state.phase = .running(take)
            return true
        }
        if !adopted {
            microphone.stop()
        }
        return adopted
    }

    // ADR 0003 D98
    private func retireBridge(of id: UUID) {
        let bridge = state.withLock { state -> (any CaptureSource)? in
            guard case .running(var take) = state.phase, take.id == id else { return nil }
            defer {
                take.bridge = nil
                state.phase = .running(take)
            }
            return take.bridge
        }
        guard let bridge else { return }
        bridge.stop()
        Log.audio.notice("bridge handed over")
    }

    @discardableResult
    private func end(with failure: CaptureError?, take id: UUID? = nil) -> CaptureSummary? {
        let take = state.withLock { state -> Take? in
            guard case .running(let take) = state.phase, id == nil || take.id == id else {
                return nil
            }
            state.phase = .idle
            state.failure = failure
            return take
        }
        guard let take else { return nil }
        if take.isReady {
            // ADR 0003 D99
            ready.withLock { ready in
                guard ready?.feeding === take.stream else { return }
                ready?.feeding = nil
                ready?.backlog = nil
            }
        }
        take.bridge?.stop()
        take.microphone?.stop()
        take.stream.finish()
        let bridged = take.stream.bridgedSeconds
        if take.isBridged {
            Log.audio.notice("bridge carried \(Int(bridged * 1000)) ms")
        }
        Log.takes.endInterval("capture", take.interval)
        if let failure {
            Log.audio.error("capture ended: \(failure)")
        } else {
            Log.audio.info("capture stopped")
        }
        return CaptureSummary(
            device: take.device, bridged: take.isBridged ? .seconds(bridged) : nil)
    }
}
