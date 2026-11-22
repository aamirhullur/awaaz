import Foundation

// ADR 0001 D10
nonisolated struct TakeAudio: Sendable {
    // ADR 0001 D11
    let samples: [Float]
    let recording: RecordedAudio?
}
