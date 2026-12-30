import AVFoundation
import AwaazHotkey
import AwaazStore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazAudio

nonisolated final class NumberedSource: CaptureSource {
    static let frames = Int(FormatConverter.sampleRate * ChunkAssembler.bufferSeconds)
    static let origin = AVAudioTime.hostTime(forSeconds: 1_000)
    private static let step: Float = 1 / Float(1 << 18)

    private let state = Mutex<(sink: (@Sendable (CapturedBuffer) -> Void)?, sent: Int)>((nil, 0))

    var isRunning: Bool { state.withLock { $0.sink != nil } }
    var sent: Int { state.withLock { $0.sent } }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        state.withLock { $0.sink = sink }
    }

    func stop() { state.withLock { $0.sink = nil } }

    func deliver(seconds: Double) {
        for _ in 0..<Int((seconds / ChunkAssembler.bufferSeconds).rounded()) {
            let (sink, first) = state.withLock { state in
                defer { state.sent += Self.frames }
                return (state.sink, state.sent)
            }
            guard
                let pcm = AVAudioPCMBuffer(
                    pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(Self.frames)),
                let data = pcm.floatChannelData?[0]
            else { return }
            pcm.frameLength = AVAudioFrameCount(Self.frames)
            for frame in 0..<Self.frames { data[frame] = Self.sample(first + frame) }
            sink?(
                CapturedBuffer(
                    buffer: pcm, time: AVAudioTime(hostTime: Self.hostTime(of: first)),
                    level: AudioLevel(measuring: pcm)))
        }
    }

    static func sample(_ number: Int) -> Float { Float(number) * step }
    static func number(_ sample: Float) -> Int { Int((sample / step).rounded()) }

    static func hostTime(of number: Int) -> UInt64 {
        origin + AVAudioTime.hostTime(forSeconds: Double(number) / FormatConverter.sampleRate)
    }
}

nonisolated final class NumberedCapture: AudioCapturing {
    let source = NumberedSource()
    let started = DispatchSemaphore(value: 0)
    private let capture: MicrophoneCapture

    init(pressedAfter seconds: Double) {
        let source = source
        let now = NumberedSource.origin + AVAudioTime.hostTime(forSeconds: seconds)
        capture = MicrophoneCapture(
            open: { _ throws(CaptureError) in source }, bridge: { _ in nil },
            authorization: { .authorized }, hostTime: { now })
    }

    var failure: CaptureError? { capture.failure }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: .now, preRoll: true)
    }

    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        defer { started.signal() }
        return try await capture.start(
            device: FakeCapture.builtIn, pressed: pressed, preRoll: preRoll)
    }

    func stop() async -> CaptureSummary? { await capture.stop() }

    func openBeforeThePress() async { await capture.keepReady(on: FakeCapture.builtIn) }

    func close() async { await capture.keepReady(on: nil) }
}

// ADR 0003 D224
extension MicrophoneFirstTests {
    nonisolated enum Microphone: CaseIterable {
        case opened, keptOpen, keptOpenBesideSpeakers
    }

    nonisolated enum End: CaseIterable {
        case escape, abandon, release, lock, recognizerRefuses, microphoneRefuses, microphoneDies
    }

    nonisolated static let longestRead = 3.8

    @Test(arguments: Microphone.allCases)
    func theLongestReadLosesNoAudio(microphone: Microphone) async throws {
        let before = microphone == .opened ? 0.0 : 1.0
        let numbered = NumberedCapture(pressedAfter: before)
        let source = numbered.source
        if microphone != .opened {
            await numbered.openBeforeThePress()
            source.deliver(seconds: before)
        }
        let heard = Mutex<[CapturedBuffer]>([])
        let recognizer = FakeRecognizer(
            takes: ["hello there"], listens: { buffer in heard.withLock { $0.append(buffer) } })
        try await withRig(
            playing: microphone == .keptOpenBesideSpeakers ? .speakers : nil, real: numbered,
            recognizer: recognizer
        ) { rig in
            try FileManager.default.createDirectory(
                at: StoreOpener.scratchDirectory(in: rig.store.directory),
                withIntermediateDirectories: true)
            rig.read.hold { source.deliver(seconds: Self.longestRead) }
            let pressed = source.sent
            rig.coordinator.hotkeyEvent(.down)
            source.deliver(seconds: 1)
            let sent = source.sent
            #expect(sent == pressed + Int((Self.longestRead + 1) * FormatConverter.sampleRate))
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.storedTakes() == 1 })

            let buffers = heard.withLock { $0 }
            var samples: [Int] = []
            for buffer in buffers {
                let data = try #require(buffer.buffer.floatChannelData?[0])
                for frame in 0..<Int(buffer.buffer.frameLength) {
                    samples.append(NumberedSource.number(data[frame]))
                }
            }
            let first = try #require(samples.first)
            #expect(samples == Array(first..<sent))
            switch microphone {
            case .opened: #expect(first == 0)
            case .keptOpen: #expect(first <= pressed - 7_200)
            case .keptOpenBesideSpeakers: #expect(first <= pressed)
            }
            #expect(buffers.first?.time.hostTime == NumberedSource.hostTime(of: first))
            #expect(buffers.first?.time.sampleTime == 0)

            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.audioPath != nil)
            #expect(stored.durationMs == (sent - first) / 16)
            let perLevel = 1_280
            let levels = stride(from: first, to: sent - perLevel + 1, by: perLevel).map { start in
                let sum = (start..<start + perLevel).reduce(Float(0)) {
                    $0 + NumberedSource.sample($1) * NumberedSource.sample($1)
                }
                return LevelHistory.storedLevel(
                    Brand.Panel.tracePoint(rms: (sum / Float(perLevel)).squareRoot()))
            }
            #expect(stored.levels == levels)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            await numbered.close()
            #expect(!source.isRunning)
        }
    }

    @Test(arguments: End.allCases)
    func anEndDuringTheLongestReadLeavesNoMicrophoneAndNoMutedApp(end: End) async throws {
        try await withRig(
            playing: .speakers, refuses: end == .microphoneRefuses, dies: end == .microphoneDies,
            recognizer: FakeRecognizer(
                takes: ["hello there"], refusals: end == .recognizerRefuses ? 1 : 0)
        ) { rig in
            let event: HotkeyEvent? =
                switch end {
                case .escape: .escape
                case .abandon: .abandon
                case .release: .up
                case .lock: .lock
                case .recognizerRefuses, .microphoneRefuses, .microphoneDies: nil
                }
            let handled = Mutex(event == nil)
            rig.read.hold { [coordinator = rig.coordinator] in
                guard let event else { return }
                Task { @MainActor in
                    coordinator.hotkeyEvent(event)
                    handled.withLock { $0 = true }
                }
            }
            rig.coordinator.hotkeyEvent(.down)
            #expect(rig.log.steps.last == .readEnded)
            #expect(await eventually { handled.withLock { $0 } })
            if end == .lock {
                #expect(await eventually { rig.log.asks == 2 && rig.capture.isRunning })
                #expect(rig.coordinator.takePhases.count == 1)
                rig.coordinator.hotkeyEvent(.escape)
            }
            #expect(await eventually { rig.isAtRest })
            let muted = rig.log.steps.count { $0 == .muted }
            #expect(muted == (end == .lock ? 2 : 1))
            #expect(await eventually { rig.log.steps.count { $0 == .otherAudioBack } == muted })
            #expect(rig.log.stops == (end == .microphoneRefuses ? 0 : rig.log.asks))
        }
    }
}
