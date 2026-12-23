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
        var recordingFailed = false
        var samples = TakeSamples(takeID: takeID)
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
            samples.append(captured.buffer)
            if let audioURL, !recordingFailed {
                do {
                    if recorder == nil {
                        recorder = try TakeRecorder(
                            url: audioURL, sourceFormat: captured.buffer.format)
                    }
                    try recorder?.append(captured)
                } catch {
                    recordingFailed = true
                    Logger.app.error(
                        "take \(takeID, privacy: .public) recording stopped: \(error)")
                }
            }
            let completed = bucketer.add(captured.buffer)
            if !completed.isEmpty {
                await levels(completed)
            }
        }
        return TakeAudio(samples: samples.finish(), recording: finish(recorder, recordingFailed))
    }

    private func finish(_ recorder: TakeRecorder?, _ failed: Bool) -> RecordedAudio? {
        guard var finished = recorder, !failed else { return nil }
        do {
            try finished.finish()
        } catch {
            Logger.app.error("take \(takeID, privacy: .public) recording not closed: \(error)")
            return nil
        }
        return RecordedAudio(url: finished.url, duration: finished.duration)
    }
}
