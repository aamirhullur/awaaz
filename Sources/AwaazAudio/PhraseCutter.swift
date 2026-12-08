import AVFAudio

// ADR 0003 D193
/// Follows one call track as its buffers come: passes its audio on, says where each phrase opens and ends at the speaker's pauses (`PhraseRule`), and drops what a skip covers.
public struct PhraseCutter: Sendable {
    /// What the track did, in the order it did it.
    public enum Event: Sendable, Equatable {
        /// Samples of the track, mono Float32 at `PhraseCutter.sampleRate`, the first at host time `start`.
        case audio(start: UInt64, samples: [Float])
        /// A phrase opened; its audio starts at this host time, a pad before its first voice.
        case opened(UInt64)
        /// The open phrase ended at this host time, a pad after its last voice, with the RMS of its voice.
        case ended(UInt64, level: Float)
        // ADR 0003 D197
        /// A skip reached back to this host time: audio passed on from here was dictated and is not the call's.
        case cut(UInt64)
    }

    /// The rate the track is followed at, `CaptureStream.format`'s.
    public static let sampleRate = FormatConverter.sampleRate

    // ADR 0003 D196
    static let gap = 0.1

    private static let bucketFrames = Int(sampleRate * PhraseRule.bucket)

    private struct Skip {
        let start: UInt64
        var end: UInt64?
    }

    private var noise = NoiseFloor()
    private var rule = PhraseRule()
    private var times: [UInt64] = []
    private var timesBase = 0
    private var partial: [Float] = []
    private var partialStart: UInt64?
    private var bucketEnd: UInt64?
    private var previousBuffer: (start: UInt64, frames: Int)?
    private var lastEnd: UInt64?
    private var skips: [Skip] = []
    private var events: [Event] = []

    // ADR 0017 D10
    /// The host time the latest buffer holding speech ends at: a voice at least `AudioLevel.speechFloor` loud. Nil before any.
    public private(set) var lastSpeech: UInt64?

    public init() {}

    /// The RMS of the open phrase's voice so far, nil when none is open.
    public var openLevel: Float? { rule.openLevel }

    /// Adds the track's next buffer, in `CaptureStream.format`, and returns what it did, oldest first.
    public mutating func add(_ captured: CapturedBuffer) -> [Event] {
        let pcm = captured.buffer
        precondition(
            pcm.format.sampleRate == Self.sampleRate
                && pcm.format.commonFormat == .pcmFormatFloat32,
            "phrases are found in CaptureStream.format buffers")
        let frames = Int(pcm.frameLength)
        defer { events = [] }
        // ADR 0003 D204
        guard
            let start =
                captured.time.isHostTimeValid
                ? captured.time.hostTime
                : previousBuffer.map({ $0.start + Self.ticks($0.frames) })
        else { return events }
        // ADR 0003 D197
        var offset =
            previousBuffer.map {
                Self.frames(from: start, to: $0.start + Self.ticks($0.frames - 1) + 1)
            } ?? 0
        guard offset < frames, let channel = pcm.floatChannelData?[0] else { return events }
        previousBuffer = (start, frames)
        let samples = UnsafeBufferPointer(start: channel, count: frames)
        while offset < frames {
            let time = start + Self.ticks(offset)
            let before = skips.count
            skips.removeAll { $0.end.map { $0 <= time } ?? false }
            if skips.count < before {
                close(at: nil)
            }
            if let skip = skips.first(where: { $0.start <= time }) {
                close(at: nil)
                offset = min(skip.end.map { Self.frames(from: start, to: $0) } ?? frames, frames)
                continue
            }
            let next =
                skips.map { Self.frames(from: start, to: $0.start) }.min()
                ?? frames
            let count = min(next, frames) - offset
            append(Array(samples[offset..<(offset + count)]), at: time)
            offset += count
        }
        return events
    }

    // ADR 0003 D197
    /// Drops the track's audio from host time `start` until `keep(from:)`, as while the person dictates mid-call, and returns what that did: the open phrase ends there, at the latest, once the track's audio has reached it.
    public mutating func skip(from start: UInt64) -> [Event] {
        guard !skips.contains(where: { $0.end == nil }) else { return [] }
        skips.append(Skip(start: start, end: nil))
        defer { events = [] }
        // ADR 0003 D211
        guard let lastEnd, lastEnd > start else { return events }
        close(at: start)
        events.append(.cut(start))
        self.lastEnd = start
        return events
    }

    /// Keeps the track's audio again from host time `end`, after `skip(from:)`.
    public mutating func keep(from end: UInt64) {
        guard let index = skips.lastIndex(where: { $0.end == nil }) else { return }
        skips[index].end = max(end, skips[index].start)
    }

    // ADR 0003 D206
    /// The earliest host time a phrase not yet opened can start at; nil before any audio.
    public var settled: UInt64? {
        time(of: rule.settled)
    }

    /// Ends the track and returns what that did: the open phrase ends.
    public mutating func finish() -> [Event] {
        defer { events = [] }
        close(at: nil)
        return events
    }

    private mutating func append(_ samples: [Float], at time: UInt64) {
        if let lastEnd, time > lastEnd + Self.ticks(seconds: Self.gap) {
            close(at: nil)
        }
        guard !samples.isEmpty else { return }
        events.append(.audio(start: time, samples: samples))
        var speech = false
        var index = 0
        var at = time
        while index < samples.count {
            if partial.isEmpty { partialStart = at }
            let taken = min(Self.bucketFrames - partial.count, samples.count - index)
            partial += samples[index..<(index + taken)]
            index += taken
            at = time + Self.ticks(index)
            if partial.count == Self.bucketFrames {
                speech = bucket() || speech
            }
        }
        lastEnd = time + Self.ticks(samples.count)
        if speech {
            lastSpeech = lastEnd
        }
    }

    @discardableResult
    private mutating func bucket() -> Bool {
        guard let start = partialStart, !partial.isEmpty else { return false }
        let power = partial.reduce(Float(0)) { $0 + $1 * $1 } / Float(partial.count)
        let rms = power.squareRoot()
        bucketEnd = start + Self.ticks(partial.count)
        partial = []
        partialStart = nil
        let decibels = AudioLevel.decibels(rms)
        noise.add(decibels)
        let voiced = decibels >= noise.voiceThreshold
        times.append(start)
        handle(rule.add(rms: rms, voiced: voiced))
        trimTimes()
        return voiced && decibels >= AudioLevel.speechFloor
    }

    private mutating func close(at limit: UInt64?) {
        if !partial.isEmpty {
            bucket()
        }
        handle(rule.close(), before: limit)
        trimTimes()
    }

    private mutating func handle(_ found: [PhraseRule.Event], before limit: UInt64? = nil) {
        for event in found {
            switch event {
            case .opened(let start):
                guard let time = time(of: start) else { continue }
                events.append(.opened(time))
            case .ended(let end, let level):
                guard let time = time(of: end) else { continue }
                events.append(.ended(limit.map { min($0, time) } ?? time, level: level))
            }
        }
    }

    private func time(of bucket: Int) -> UInt64? {
        let index = bucket - timesBase
        if index >= 0, index < times.count { return times[index] }
        if index >= times.count { return bucketEnd }
        return times.first
    }

    private mutating func trimTimes() {
        let keep = min(rule.settled, rule.count - PhraseRule.quietBuckets - 1) - timesBase
        guard keep > 64 else { return }
        let dropped = min(keep, times.count)
        times.removeFirst(dropped)
        timesBase += dropped
    }

    private static func ticks(_ frames: Int) -> UInt64 {
        ticks(seconds: Double(frames) / sampleRate)
    }

    private static func ticks(seconds: Double) -> UInt64 {
        AVAudioTime.hostTime(forSeconds: seconds)
    }

    private static func frames(from start: UInt64, to end: UInt64) -> Int {
        guard end > start else { return 0 }
        let elapsed = end - start
        let nearest = Int((AVAudioTime.seconds(forHostTime: elapsed) * sampleRate).rounded())
        return ticks(nearest) < elapsed ? nearest + 1 : nearest
    }
}
