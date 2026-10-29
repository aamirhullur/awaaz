import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import os

/// One take's audio, off the main actor: feeds every captured buffer to the recognizer, keeps
/// the take's 16 kHz mono samples in memory, records the 16 kHz m4a for
/// history when asked, and cuts the level into 80 ms buckets for the trace.
nonisolated struct AudioPump {
    let takeID: UUID
    let recognizer: any SpeechRecognizing
    /// Where the m4a goes, or nil when the take keeps no audio.
    let audioURL: URL?
    /// When the hotkey went down, to log how long the microphone took to deliver real audio.
    let pressedAt: ContinuousClock.Instant
    /// Receives the RMS of every 80 ms bucket as it completes, oldest first.
    let levels: @MainActor @Sendable ([Float]) -> Void

    /// Consumes the stream until capture stops and returns the take's samples and the
    /// recording, if there is one. The first buffer waits for `ready`, the live recognizer's
    /// start, so it hears the take from its first word; the stream holds what comes meanwhile.
    @concurrent
    func run(
        _ stream: AsyncStream<CapturedBuffer>, after ready: Task<Void, Never>? = nil
    ) async
        -> TakeAudio
    {
        await ready?.value
        var recorder: TakeRecorder?
        var recordingFailed = false
        var samples = TakeSamples(takeID: takeID)
        var bucketer = LevelBucketer(duration: Brand.Timing.meterBucket.seconds)
        var heardAudio = false
        for await captured in stream {
            // A microphone waking up delivers exact zeros before real audio.
            if !heardAudio, captured.level.peak > 0 {
                heardAudio = true
                Logger.app.notice(
                    "take \(takeID, privacy: .public) first audio \((ContinuousClock.now - pressedAt).milliseconds, privacy: .public) ms after the press"
                )
            }
            await recognizer.feed(captured)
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
