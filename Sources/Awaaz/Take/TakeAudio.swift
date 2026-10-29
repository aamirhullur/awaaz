import Foundation

/// One take's audio as the pump hands it back: every sample, for how loud the take got, and the
/// history recording when the take keeps one. Held only until the take is stored or cancelled.
nonisolated struct TakeAudio: Sendable {
    /// The whole take as mono Float32 at `SpeechAudio.sampleRate`, kept whether or not the take
    /// keeps a recording; empty when the conversion failed. Ten minutes is under 40 MB.
    let samples: [Float]
    /// The m4a for history, or nil when the take keeps no audio or the recording failed.
    let recording: RecordedAudio?
}
