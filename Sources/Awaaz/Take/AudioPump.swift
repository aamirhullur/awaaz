import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import os

// ADR 0001 D1
nonisolated struct AudioPump {
    let takeID: UUID
    let recognizer: any SpeechRecognizing
    let audioURL: URL?
    // ADR 0001 D2
    let pressedAt: ContinuousClock.Instant
    // ADR 0001 D3
    let levels: @MainActor @Sendable ([Float]) -> Void

    // ADR 0001 D4
    @concurrent
    func run(
        _ stream: AsyncStream<CapturedBuffer>, after ready: Task<Bool, Never>? = nil
    ) async
        -> TakeAudio
    {
        // ADR 0002 D142
        let started = await ready?.value ?? true
        var recorder: TakeRecorder?
        var recordingURL = audioURL
        // ADR 0003 D19
        var samples: [Float] = []
        var bucketer = LevelBucketer(duration: Brand.Timing.meterBucket.seconds)
        var heardAudio = false
        for await captured in stream {
            // ADR 0003 D5
            if !heardAudio, captured.level.peak > 0 {
                heardAudio = true
                Logger.app.notice(
                    "take \(takeID, privacy: .public) first audio \((ContinuousClock.now - pressedAt).milliseconds, privacy: .public) ms after the press"
                )
            }
            if started, !Task.isCancelled { await recognizer.feed(captured) }
            samples += captured.buffer.firstChannel
            if let url = recordingURL {
                do {
                    if recorder == nil {
                        recorder = try TakeRecorder(
                            url: url, sourceFormat: captured.buffer.format)
                    }
                    try recorder?.append(captured)
                } catch {
                    recordingURL = nil
                    recorder = nil
                    Logger.app.error(
                        "take \(takeID, privacy: .public) recording stopped: \(error)")
                }
            }
            let completed = bucketer.add(captured.buffer)
            if !completed.isEmpty {
                await levels(completed)
            }
        }
        do {
            try recorder?.finish()
        } catch {
            recorder = nil
            Logger.app.error("take \(takeID, privacy: .public) recording not closed: \(error)")
        }
        return TakeAudio(
            samples: samples,
            recording: recorder.map { RecordedAudio(url: $0.url, duration: $0.duration) })
    }
}
