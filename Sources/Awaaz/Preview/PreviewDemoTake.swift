import CoreGraphics
import Foundation
import os

/// `--preview-demo take`: one whole take on a clock. Words
/// arrive every 230 ms over a syllable-shaped level, the key is released, the writer replaces the
/// transcript, the text is inserted and the card is dispatched toward a point below the panel.
struct PreviewDemoTake {
    static let spoken = "um can you send the invoice to priya by friday and uh cc me on it thanks"
        .split(separator: " ").map(String.init)
    static let written = "Can you send the invoice to Priya by Friday and cc me on it? Thanks."
    static let device = "MacBook Pro Microphone"
    /// Seconds from hotkey down to the first word, and between words.
    static let firstWord = 0.7
    static let wordGap = 0.23
    /// Words at the end of the transcript that are still volatile.
    static let volatileTail = 2
    /// Seconds from release to the writer starting, from the writer starting to its first token,
    /// and from its first token to the insert.
    static let writerStart = 0.26
    static let firstToken = 0.38
    static let insertAfter = 1.25

    /// Where the dispatch goes, asked for once the panel is placed.
    let target: () -> CGPoint

    /// Plays the take on `model` and returns once the panel has gone.
    func run(on model: PreviewModel) async {
        let clock = ContinuousClock()
        let start = clock.now
        let level = Level(seed: 7)
        let release = Self.firstWord + Double(Self.spoken.count) * Self.wordGap + 0.25
        model.deviceName = Self.device
        model.isRawMode = false
        model.phase = .armed
        Logger.app.info("demo take armed")
        var bucket = 1
        var shownWords = 0
        while true {
            let at = Double(bucket) * LevelHistory.bucketSeconds
            guard at < release else { break }
            try? await clock.sleep(until: start.advanced(by: .seconds(at)))
            model.push([Brand.Panel.tracePoint(rms: level.rms(at: at))])
            let words = min(
                Self.spoken.count,
                max(0, Int(((at - Self.firstWord) / Self.wordGap).rounded(.down)) + 1))
            if words != shownWords {
                shownWords = words
                let firm = max(0, words - Self.volatileTail)
                model.setTranscript(
                    committed: Self.spoken[..<firm].joined(separator: " "),
                    volatile: Self.spoken[firm..<words].joined(separator: " "))
                model.phase = .listening
            }
            bucket += 1
        }
        try? await clock.sleep(until: start.advanced(by: .seconds(release)))
        model.phase = .finalizing
        Logger.app.info("demo take released")
        let writing = release + Self.writerStart
        try? await clock.sleep(until: start.advanced(by: .seconds(writing)))
        model.phase = .writing
        try? await clock.sleep(until: start.advanced(by: .seconds(writing + Self.firstToken)))
        model.write(Self.written, isFinal: true)
        Logger.app.info("demo take writing")
        try? await clock.sleep(until: start.advanced(by: .seconds(writing + Self.insertAfter)))
        model.dispatchTarget = target()
        model.phase = .inserted
        Logger.app.info("demo take inserted")
        let gone =
            writing + Self.insertAfter + Brand.Timing.insertedHold.seconds
            + Brand.Timing.dispatch.seconds + 0.4
        try? await clock.sleep(until: start.advanced(by: .seconds(gone)))
    }

    /// A syllable-shaped level: a few bursts per word at the word's time, a noise floor between.
    /// Seeded, so every run draws the same trace.
    struct Level {
        private struct Syllable {
            let at: Double
            let amplitude: Double
            let length: Double
        }

        private let syllables: [Syllable]
        private let floor: Double

        init(seed: UInt64) {
            var state = seed
            func random() -> Double {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(state >> 11) / Double(1 << 53)
            }
            var syllables: [Syllable] = []
            for (index, word) in PreviewDemoTake.spoken.enumerated() {
                let at = PreviewDemoTake.firstWord + Double(index) * PreviewDemoTake.wordGap
                let count = max(1, Int((Double(word.count) / 2.5).rounded()))
                for syllable in 0..<count {
                    syllables.append(
                        Syllable(
                            at: at + Double(syllable) * 0.09 + random() * 0.03,
                            amplitude: 0.10 + random() * 0.28, length: 0.06 + random() * 0.06))
                }
            }
            self.syllables = syllables
            floor = 0.004 + random() * 0.003
        }

        /// The RMS at `time` seconds into the take.
        func rms(at time: Double) -> Float {
            var value = floor
            for syllable in syllables {
                let elapsed = time - syllable.at
                guard elapsed > -0.02, elapsed < syllable.length + 0.08 else { continue }
                let envelope =
                    elapsed < syllable.length
                    ? sin(Double.pi * min(max(elapsed / syllable.length, 0), 1))
                    : max(0, 1 - (elapsed - syllable.length) / 0.08) * 0.3
                value += syllable.amplitude * envelope
            }
            return Float(value)
        }
    }
}
