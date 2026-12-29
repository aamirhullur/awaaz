import AVFoundation
import AwaazCore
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

// ADR 0003 D170
/// Captures a take from one input device, opened straight from the HAL (`DeviceInput`), and streams it as `CaptureStream` makes it.
public final class MicrophoneCapture: AudioCapturing {
    typealias Opener = @Sendable (AudioDevice) throws(CaptureError) -> any CaptureSource
    // ADR 0003 D225
    typealias Chooser = @Sendable (_ priority: [String], _ left: Set<String>) -> AudioDevice?

    // ADR 0003 D226
    private final class Input: Sendable {
        let device: AudioDevice
        let role: CaptureStream.Source
        let source: any CaptureSource
        private let life = Mutex(Life())

        private struct Life {
            var ending: DeviceInput.Ending?
            // ADR 0003 D225
            var hasDelivered = false
            // ADR 0003 D232
            var isClosed = false
        }

        init(on device: AudioDevice, as role: CaptureStream.Source, from source: any CaptureSource)
        {
            self.device = device
            self.role = role
            self.source = source
        }

        var ending: DeviceInput.Ending? { life.withLock { $0.ending } }
        var hasDelivered: Bool { life.withLock { $0.hasDelivered } }

        func end(_ ending: DeviceInput.Ending) {
            life.withLock { $0.ending = ending }
        }

        func close() {
            life.withLock { $0.isClosed = true }
        }

        func delivers() -> Bool {
            life.withLock { life in
                guard !life.isClosed else { return false }
                life.hasDelivered = true
                return true
            }
        }
    }

    // ADR 0003 D236
    private final class Opening: Sendable {
        let take: UUID
        let role: CaptureStream.Source
        private let tried = Mutex<Set<String>?>([])

        init(for take: UUID, as role: CaptureStream.Source) {
            self.take = take
            self.role = role
        }

        var isLeftBehind: Bool { tried.withLock { $0 == nil } }

        func tries(_ device: AudioDevice) -> Bool {
            tried.withLock { tried in
                tried?.insert(device.uid)
                return tried != nil
            }
        }

        func unlessLeftBehind(_ body: () -> Void) {
            tried.withLock { if $0 != nil { body() } }
        }

        @discardableResult
        func leaveBehind() -> Set<String> {
            tried.withLock { tried in
                defer { tried = nil }
                return tried ?? []
            }
        }
    }

    // ADR 0003 D225
    private struct Route: Sendable {
        let priority: [String]
        let changed: @Sendable (CaptureChange) -> Void
        var left: Set<String> = []
        var openings = 0
        // ADR 0003 D236
        var stuck = 0
    }

    // ADR 0003 D73
    private struct Take: @unchecked Sendable {
        let id: UUID
        let opened: AudioDevice
        let stream: CaptureStream
        let interval: OSSignpostIntervalState
        var device: AudioDevice
        var route: Route
        // ADR 0003 D74
        var microphone: Input?
        // ADR 0003 D75
        var bridge: Input?
        // ADR 0003 D76
        var isBridged = false
        // ADR 0003 D226
        var underWay: [Opening] = []
        // ADR 0003 D234
        var waits = 0
        var wait: Task<Void, Never>?
        // ADR 0003 D235
        var releasedAt: UInt64?

        mutating func hold(_ input: Input) {
            switch input.role {
            case .microphone: microphone = input
            case .bridge:
                bridge = input
                isBridged = true
            }
        }

        mutating func letGo(of input: Input) -> Bool {
            if microphone === input {
                microphone = nil
            } else if bridge === input {
                bridge = nil
            } else {
                return false
            }
            return true
        }
    }

    // ADR 0003 D78
    private struct Ready: @unchecked Sendable {
        let input: Input
        // ADR 0003 D79
        var ring: [CapturedBuffer] = []
        var feeding: CaptureStream?
        // ADR 0003 D80
        var backlog: [CapturedBuffer]?
        // ADR 0003 D81
        var heardThrough: UInt64 = 0
    }

    private struct State {
        var take: Take?
        var failure: CaptureError?
        // ADR 0003 D227
        var endedByItself: CaptureSummary?
    }

    private let state = Mutex(State())
    private let ready = Mutex<Ready?>(nil)
    // ADR 0012 D65
    private let devices = DispatchQueue(label: "com.razah.awaaz.audio.capture", qos: .userInitiated)
    private let open: Opener
    private let bridgeDevice: @Sendable (AudioDevice) -> AudioDevice?
    private let authorization: @Sendable () -> AVAuthorizationStatus
    private let next: Chooser
    private let systemDefault: @Sendable () -> AudioDevice?
    private let tail: @Sendable (AudioDevice) -> ReleaseTail
    private let stopLimit: DispatchTimeInterval
    // ADR 0013 D100
    private let clock: any Clock<Duration>
    private let hostTime: @Sendable () -> UInt64

    public convenience init() {
        self.init(
            open: { device throws(CaptureError) in try DeviceInput(device: device.id) },
            bridge: AudioDevices.bridge(for:),
            authorization: { AVCaptureDevice.authorizationStatus(for: .audio) },
            next: AudioDevices.next(priority:without:),
            systemDefault: { AudioDevices.inputs().first(where: \.isDefault) },
            tail: Self.tail(for:))
    }

    init(
        open: @escaping Opener, bridge: @escaping @Sendable (AudioDevice) -> AudioDevice?,
        authorization: @escaping @Sendable () -> AVAuthorizationStatus,
        next: @escaping Chooser = { _, _ in nil },
        systemDefault: @escaping @Sendable () -> AudioDevice? = { nil },
        tail: @escaping @Sendable (AudioDevice) -> ReleaseTail = { _ in .fixed(.zero) },
        stopLimit: DispatchTimeInterval = MicrophoneCapture.stopLimit,
        clock: any Clock<Duration> = ContinuousClock(),
        hostTime: @escaping @Sendable () -> UInt64 = { mach_absolute_time() }
    ) {
        self.open = open
        bridgeDevice = bridge
        self.authorization = authorization
        self.next = next
        self.systemDefault = systemDefault
        self.tail = tail
        self.stopLimit = stopLimit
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

    // ADR 0003 D225
    static let openingLimit = 8

    // ADR 0003 D236
    static let stuckLimit = 1

    // ADR 0003 D235
    static let missedLimit: Duration = .milliseconds(500)

    // ADR 0003 D232
    static let stopLimit: DispatchTimeInterval = .milliseconds(250)

    /// Why the last stream ended on its own, or nil when it ended through `stop` or has not ended.
    public var failure: CaptureError? {
        state.withLock { $0.failure }
    }

    /// Checks the microphone grant without prompting and starts `device`, or the default input when nil.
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
        try await start(
            device: device, pressed: pressed, preRoll: preRoll, priority: [], changed: { _ in })
    }

    @concurrent
    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool, priority: [String],
        changed: @escaping @Sendable (CaptureChange) -> Void
    ) async throws -> AsyncStream<CapturedBuffer> {
        let since = max(.zero, ContinuousClock.now - pressed)
        return try await start(
            device: device, from: hostTime() - Self.ticks(since), preRoll: preRoll,
            priority: priority, changed: changed)
    }

    // ADR 0003 D87
    func start(
        device: AudioDevice?, from pressed: UInt64, preRoll: Bool = true, priority: [String] = [],
        changed: @escaping @Sendable (CaptureChange) -> Void = { _ in }
    ) async throws -> AsyncStream<CapturedBuffer> {
        let asked = ContinuousClock.now
        let route = Route(priority: priority, changed: changed)
        // ADR 0012 D65
        return try await Blocking.run(on: devices) { [self] in
            let queued = ContinuousClock.now - asked
            if queued >= Self.queuedNotice {
                Log.audio.notice(
                    "capture start waited \(Int(queued / .milliseconds(1)), privacy: .public) ms behind a device open or close"
                )
            }
            return try startNow(device: device, by: route, from: pressed, preRoll: preRoll)
        }
    }

    static let queuedNotice: Duration = .milliseconds(5)

    private func startNow(
        device: AudioDevice?, by route: Route, from pressed: UInt64, preRoll: Bool
    ) throws -> AsyncStream<CapturedBuffer> {
        let status = authorization()
        guard status == .authorized else {
            throw CaptureError.microphoneNotAuthorized(status)
        }
        guard let device = device ?? systemDefault() else {
            throw CaptureError.engineFailed("no input device")
        }
        let isIdle = state.withLock { state -> Bool in
            guard state.take == nil else { return false }
            state.failure = nil
            state.endedByItself = nil
            return true
        }
        guard isIdle else {
            throw CaptureError.alreadyRunning
        }
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream(
            bufferingPolicy: .bufferingNewest(Self.streamCapacity))
        let id = UUID()
        let output = CaptureStream(into: continuation) { [weak self] in
            self?.retireBridge(of: id)
        }
        var route = route
        let first: (device: AudioDevice, input: Input)
        if let ready = readyInput(on: device, from: pressed, preRoll: preRoll, into: output) {
            first = (device, ready)
        } else {
            do {
                first = try openAtPress(
                    device, by: &route, through: Opening(for: id, as: .microphone), into: output)
            } catch {
                continuation.finish()
                throw error
            }
        }
        // ADR 0003 D89
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            devices.async { [self] in _ = end(with: nil, take: id) }
        }
        var take = Take(
            id: id, opened: first.device, stream: output,
            interval: Log.takes.beginInterval("capture"), device: first.device, route: route)
        take.hold(first.input)
        state.withLock { [take] in $0.take = take }
        drainBacklog(into: output)
        if first.device != device { route.changed(.moved(first.device)) }
        // ADR 0003 D95
        if first.input.role == .bridge { openAside(first.device, as: .microphone, for: take) }
        return stream
    }

    // ADR 0003 D169
    /// Stops the take's inputs once they have delivered the audio past the call that the device's tail asks for, and ends its stream.
    @concurrent
    @discardableResult
    public func stop() async -> CaptureSummary? {
        let called = hostTime()
        // ADR 0012 D65
        let running = await Blocking.run(on: devices) { [self] in
            state.withLock { state -> (CaptureStream, ReleaseTail)? in
                state.take?.releasedAt = called
                return state.take.map { ($0.stream, tail($0.device)) }
            }
        }
        Log.audio.info(
            "capture stop asked, \(running == nil ? "nothing running" : "waiting out the tail", privacy: .public)"
        )
        if let (stream, tail) = running, tail.maximum > .zero {
            let waited = clock.stopwatch()
            while waited() < tail.maximum + Self.tailGrace {
                let heard = stream.heard
                // ADR 0003 D227
                if stream.isFinished { break }
                if tail.isComplete(
                    release: called, through: heard.through, lastVoice: heard.lastVoice)
                {
                    break
                }
                try? await clock.sleep(for: .milliseconds(5))
            }
        }
        // ADR 0012 D65
        return await Blocking.run(on: devices) { [self] in end(with: nil) ?? endedByItself() }
    }

    // ADR 0003 D227
    private func endedByItself() -> CaptureSummary? {
        state.withLock { state -> CaptureSummary? in
            defer { state.endedByItself = nil }
            return state.endedByItself
        }
    }

    // ADR 0003 D230
    private func openAtPress(
        _ first: AudioDevice, by route: inout Route, through opening: Opening,
        into output: CaptureStream
    ) throws(CaptureError) -> (device: AudioDevice, input: Input) {
        do throws(CaptureError) {
            return try openMicrophone(first, by: &route, through: opening, into: output)
        } catch {
            guard let last = systemDefault(), !route.left.contains(last.uid) else { throw error }
            Log.audio.notice("no microphone of the person's order started, the default is tried")
            return (
                last, try openInput(on: last, passing: route.left, through: opening, into: output)
            )
        }
    }

    // ADR 0003 D225
    private func openMicrophone(
        _ first: AudioDevice?, by route: inout Route, through opening: Opening,
        into output: CaptureStream
    ) throws(CaptureError) -> (device: AudioDevice, input: Input) {
        var refusal = CaptureError.engineFailed("no input device")
        var candidate = first
        while let device = candidate, route.openings < Self.openingLimit, !opening.isLeftBehind {
            route.openings += 1
            do throws(CaptureError) {
                let input = try openInput(
                    on: device, passing: route.left, through: opening, into: output)
                return (device, input)
            } catch {
                Log.audio.error("a microphone did not start, the next one is tried: \(error)")
                refusal = error
                route.left.insert(device.uid)
                candidate = next(route.priority, route.left)
                // ADR 0003 D234
                devices.async { [self] in
                    if !opening.isLeftBehind { waitToHear(opening.take) }
                }
            }
        }
        throw refusal
    }

    private func openInput(
        on device: AudioDevice, passing left: Set<String>, through opening: Opening,
        into output: CaptureStream
    ) throws(CaptureError) -> Input {
        // ADR 0003 D88
        if let bridge = bridgeDevice(device), !left.contains(bridge.uid) {
            opening.unlessLeftBehind { output.move(bridged: true) }
            if let input = startBridge(on: bridge, through: opening, into: output) { return input }
        }
        opening.unlessLeftBehind { output.move(bridged: false) }
        return try startInput(on: device, as: .microphone, through: opening, into: output)
    }

    // ADR 0003 D168
    /// Keeps `device` open between takes so the next take begins before its press; nil, a Bluetooth headset or no grant closes it.
    @concurrent
    public func keepReady(on device: AudioDevice?) async {
        // ADR 0012 D65
        await Blocking.run(on: devices) { [self] in keepReadyNow(on: device) }
    }

    private func keepReadyNow(on device: AudioDevice?) {
        let wanted = device.flatMap {
            $0.transport == .bluetooth || authorization() != .authorized ? nil : $0
        }
        guard state.withLock({ $0.take == nil }) else { return }
        let current = ready.withLock { $0 }
        if let current, let wanted, current.input.device.id == wanted.id,
            !isStale(current.heardThrough)
        {
            return
        }
        closeReady()
        guard let wanted else { return }
        do throws(CaptureError) {
            let input = Input(on: wanted, as: .microphone, from: try open(wanted))
            ready.withLock { $0 = Ready(input: input) }
            try begin(input) { [weak self] in self?.readyHeard($0) }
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
        close(old.input)
        Log.audio.info("ready microphone closed")
    }

    // ADR 0003 D90
    private func readyInput(
        on device: AudioDevice, from pressed: UInt64, preRoll: Bool, into output: CaptureStream
    ) -> Input? {
        guard device.transport != .bluetooth else {
            closeReady()
            return nil
        }
        let cut = preRoll ? pressed - min(pressed, Self.ticks(Self.preRoll)) : pressed
        let taken = ready.withLock { ready -> Input? in
            guard var current = ready, current.input.device.id == device.id,
                current.feeding == nil, !isStale(current.heardThrough)
            else { return nil }
            current.backlog = current.ring.filter { Self.end(of: $0) > cut }
            current.ring = []
            current.feeding = output
            ready = current
            return current.input
        }
        guard let taken else {
            closeReady()
            return nil
        }
        Log.audio.notice("capture started on the ready microphone")
        return taken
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
        guard sent > 0 else { return }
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

    private func startInput(
        on device: AudioDevice, as role: CaptureStream.Source, through opening: Opening,
        into output: CaptureStream
    ) throws(CaptureError) -> Input {
        guard opening.tries(device) else { throw .engineFailed("the take went on without it") }
        let began = ContinuousClock.now
        let input = Input(on: device, as: role, from: try open(device))
        try begin(input) { buffer in
            opening.unlessLeftBehind { output.receive(buffer, from: role) }
        }
        Log.audio.notice(
            "\(role == .bridge ? "bridge" : "capture", privacy: .public) started transport=\(String(describing: device.transport), privacy: .public) in \(ContinuousClock.now - began, privacy: .public)"
        )
        return input
    }

    // ADR 0003 D226
    private func begin(
        _ input: Input, into sink: @escaping @Sendable (CapturedBuffer) -> Void
    ) throws(CaptureError) {
        let heard: @Sendable (CapturedBuffer) -> Void = { [weak input] buffer in
            guard input?.delivers() == true else { return }
            sink(buffer)
        }
        try input.source.start(into: heard) { [weak self, weak input] ending in
            guard let self, let input else { return }
            input.end(ending)
            devices.async { [self] in ended(input, ending) }
        }
    }

    // ADR 0003 D232
    private func close(_ inputs: Input?...) {
        let inputs = inputs.compactMap { $0 }
        let stopping = DispatchGroup()
        for input in inputs {
            // ADR 0012 D65
            DispatchQueue.global(qos: .userInitiated).async(group: stopping) {
                input.source.stop()
            }
        }
        if stopping.wait(timeout: .now() + stopLimit) != .success {
            Log.audio.error("an input is slow to stop, the capture goes on without waiting for it")
        }
        for input in inputs { input.close() }
    }

    // ADR 0003 D94
    private func startBridge(
        on device: AudioDevice, through opening: Opening, into output: CaptureStream
    ) -> Input? {
        do throws(CaptureError) {
            return try startInput(on: device, as: .bridge, through: opening, into: output)
        } catch {
            Log.audio.error("bridge not started, the take runs on the headset alone: \(error)")
            return nil
        }
    }

    // ADR 0003 D95
    private func openAside(
        _ device: AudioDevice, as role: CaptureStream.Source, for take: Take
    ) {
        let (id, output) = (take.id, take.stream)
        let opening = Opening(for: id, as: role)
        guard change(id, { $0.underWay.append(opening) }) != nil else { return }
        // ADR 0012 D65
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let opened: Input?
            do throws(CaptureError) {
                opened = try startInput(on: device, as: role, through: opening, into: output)
            } catch {
                Log.audio.error("an input of a running take did not start: \(error)")
                opened = nil
            }
            devices.async { [self] in
                guard conclude(opening) else {
                    close(opened)
                    return
                }
                if let opened {
                    adopt(opened, into: id)
                } else {
                    carryOn(id, without: device, as: role)
                }
            }
        }
    }

    // ADR 0003 D236
    private func conclude(_ opening: Opening) -> Bool {
        state.withLock { state -> Bool in
            guard state.take?.id == opening.take,
                let place = state.take?.underWay.firstIndex(where: { $0 === opening })
            else { return false }
            state.take?.underWay.remove(at: place)
            return true
        }
    }

    // ADR 0003 D96
    private func ended(_ input: Input, _ ending: DeviceInput.Ending) {
        let wasReady = ready.withLock { $0?.input === input }
        let ran = state.withLock { state -> Take? in
            guard state.take?.letGo(of: input) == true else { return nil }
            // ADR 0003 D225
            if input.hasDelivered {
                state.take?.route.openings = 0
                state.take?.route.stuck = 0
            }
            return state.take
        }
        guard wasReady || ran != nil else { return }
        close(input)
        if wasReady { ready.withLock { $0 = nil } }
        guard let take = ran else {
            // ADR 0003 D93
            if ending == .formatChanged {
                keepReadyNow(on: input.device)
            } else {
                Log.audio.error("the ready microphone went away")
            }
            return
        }
        guard ending == .formatChanged, take.route.openings < Self.openingLimit else {
            Log.audio.error("an input of a running take went away")
            carryOn(take.id, without: input.device, as: input.role)
            return
        }
        Log.audio.notice("an input of a running take changed its format, opening it again")
        interrupt(take, for: .rateChange)
        change(take.id) { $0.route.openings += 1 }
        openAside(input.device, as: input.role, for: take)
    }

    // ADR 0003 D225
    private func carryOn(
        _ id: UUID, without device: AudioDevice, as role: CaptureStream.Source
    ) {
        guard let take = change(id, { $0.route.left.insert(device.uid) }) else { return }
        interrupt(take, for: .loss)
        // ADR 0003 D228
        take.stream.lose(role)
        moveOn(take, from: device)
    }

    // ADR 0003 D226
    private func moveOn(_ take: Take, from device: AudioDevice) {
        let id = take.id
        guard take.microphone == nil, take.underWay.isEmpty else { return }
        if let bridge = take.bridge, take.stream.isBridging {
            change(id) { $0.device = bridge.device }
            take.route.changed(.moved(bridge.device))
            Log.audio.notice("the bridge carries the rest of the take")
            return
        }
        close(take.bridge)
        let opening = Opening(for: id, as: .microphone)
        change(id) {
            $0.bridge = nil
            $0.underWay.append(opening)
        }
        // ADR 0012 D65
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var route = take.route
            let opened = try? openMicrophone(
                next(route.priority, route.left), by: &route, through: opening, into: take.stream)
            let taken = route
            devices.async { [self] in
                guard conclude(opening) else {
                    close(opened?.input)
                    return
                }
                guard let opened else {
                    end(with: .deviceGone(device), take: id)
                    return
                }
                let moved = change(id) {
                    $0.route = taken
                    $0.device = opened.device
                }
                if let moved {
                    Log.audio.notice("the take carries on with the next microphone")
                    taken.changed(.moved(opened.device))
                    if opened.input.role == .bridge {
                        openAside(opened.device, as: .microphone, for: moved)
                    }
                }
                adopt(opened.input, into: id)
            }
        }
    }

    // ADR 0003 D97
    private func adopt(_ input: Input, into id: UUID) {
        guard let adopted = change(id, { $0.hold(input) }) else { return }
        waitToHear(id)
        if let ending = input.ending {
            ended(input, ending)
        } else if adopted.microphone == nil {
            moveOn(adopted, from: adopted.device)
        } else if input.role == .bridge, !adopted.stream.isBridging {
            retireBridge(of: id)
        }
    }

    // ADR 0003 D234
    private func interrupt(_ take: Take, for cause: Interruption) {
        take.stream.breakOff(for: cause, at: hostTime())
        waitToHear(take.id)
    }

    // ADR 0003 D234
    private func waitToHear(_ id: UUID) {
        guard let take = state.withLock({ $0.take }), take.id == id,
            let patience = take.stream.interruption?.patience
        else { return }
        let number = take.waits + 1
        let wait = Task { [weak self, clock] in
            guard (try? await clock.sleep(for: patience)) != nil, let self else { return }
            devices.async { [self] in giveUp(id, on: number) }
        }
        take.wait?.cancel()
        change(id) {
            $0.waits = number
            $0.wait = wait
        }
    }

    // ADR 0003 D234
    private func giveUp(_ id: UUID, on wait: Int) {
        guard let take = state.withLock({ $0.take }), take.id == id, take.waits == wait,
            take.stream.interruption != nil
        else { return }
        if let bridge = take.bridge {
            Log.audio.error("a bridge brought no audio, the take goes on without it")
            ended(bridge, .gone)
        } else if !take.underWay.isEmpty {
            passOver(take)
        } else if let microphone = take.microphone {
            Log.audio.error("a microphone brought no audio, the take goes on without it")
            ended(microphone, .gone)
        }
    }

    // ADR 0003 D236
    private func passOver(_ take: Take) {
        guard take.route.stuck < Self.stuckLimit else {
            Log.audio.error("no microphone opens, the take ends")
            end(with: .deviceGone(take.device), take: take.id)
            return
        }
        Log.audio.error("a microphone does not open, the take goes on without waiting for it")
        let tried = take.underWay.reduce(into: Set<String>()) { $0.formUnion($1.leaveBehind()) }
        let passed = change(take.id) {
            $0.underWay = []
            $0.route.left.formUnion(tried)
            $0.route.openings += tried.count
            $0.route.stuck += 1
        }
        guard let passed else { return }
        interrupt(passed, for: .loss)
        for opening in take.underWay { passed.stream.lose(opening.role) }
        moveOn(passed, from: passed.device)
    }

    @discardableResult
    private func change(_ id: UUID, _ change: (inout Take) -> Void) -> Take? {
        state.withLock { state in
            guard var take = state.take, take.id == id else { return nil }
            change(&take)
            state.take = take
            return take
        }
    }

    // ADR 0003 D98
    private func retireBridge(of id: UUID) {
        devices.async { [self] in
            var bridge: Input?
            change(id) { take in
                guard !take.stream.isBridging else { return }
                bridge = take.bridge
                take.bridge = nil
            }
            guard let bridge else { return }
            close(bridge)
            Log.audio.notice("bridge handed over")
        }
    }

    @discardableResult
    private func end(with failure: CaptureError?, take id: UUID? = nil) -> CaptureSummary? {
        let take = state.withLock { state -> Take? in
            guard let take = state.take, id == nil || take.id == id else { return nil }
            state.take = nil
            state.failure = failure
            return take
        }
        guard let take else { return nil }
        take.wait?.cancel()
        // ADR 0003 D236
        for opening in take.underWay { opening.leaveBehind() }
        // ADR 0003 D99
        let staysOpen = ready.withLock { ready -> Bool in
            guard ready?.feeding === take.stream else { return false }
            ready?.feeding = nil
            ready?.backlog = nil
            return true
        }
        close(take.bridge, staysOpen ? nil : take.microphone)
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
        let missed = take.stream.missed(by: take.releasedAt ?? hostTime())
        let summary = CaptureSummary(
            device: take.opened, bridged: take.isBridged ? .seconds(bridged) : nil,
            missedWords: missed >= Self.missedLimit)
        if let failure {
            state.withLock { $0.endedByItself = summary }
            take.route.changed(.ended(failure, heard: take.stream.hasSent))
        }
        return summary
    }
}
