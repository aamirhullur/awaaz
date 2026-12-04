import AVFAudio

// ADR 0003 D193
/// Cuts one call track into pieces at the speaker's pauses, to be heard while the call goes on: each holds a voice, lasts at most 10 s and keeps a short pad of silence at each end.
public struct PauseCutter: Sendable {
    /// A stretch of one track with a voice in it.
    public struct Piece: Sendable, Equatable {
        /// Its samples, mono Float32 at `PauseCutter.sampleRate`.
        public let samples: [Float]
        /// The host time of its first sample, on the clock both tracks share.
        public let start: UInt64
        // ADR 0003 D194
        /// Its loudest sample and the RMS of its voiced stretches, to compare one track's level with the other's.
        public let level: AudioLevel

        public init(samples: [Float], start: UInt64, level: AudioLevel) {
            self.samples = samples
            self.start = start
            self.level = level
        }

        /// How long it lasts.
        public var duration: Duration {
            .seconds(Double(samples.count) / PauseCutter.sampleRate)
        }
    }

    /// The rate pieces are cut at, `CaptureStream.format`'s.
    public static let sampleRate = FormatConverter.sampleRate

    // ADR 0003 D195
    static let bucket = 0.02
    static let pause = 0.6
    static let speech = 1.0
    static let longest = 10.0
    static let pad = 0.2
    // ADR 0003 D196
    static let gap = 0.1

    private static let bucketFrames = Int(sampleRate * bucket)

    private struct Skip {
        let start: UInt64
        var end: UInt64?
    }

    private struct Span {
        let time: UInt64
        let firstFrame: Int
        let endFrame: Int

        func time(of frame: Int) -> UInt64 {
            time + PauseCutter.ticks(frame - firstFrame)
        }
    }

    private var noise = NoiseFloor()
    private var bucketer = LevelBucketer(duration: bucket)
    private var audio: [Float] = []
    private var levels: [Float] = []
    private var voiced: [Bool] = []
    private var firstVoice: Int?
    private var lastVoice = 0
    private var voiceBuckets = 0
    private var spans: [Span] = []
    private var previousBuffer: (start: UInt64, frames: Int)?
    private var trimmed = 0
    private var skips: [Skip] = []
    private var ready: [Piece] = []

    // ADR 0017 D10
    /// The host time the latest buffer holding speech ends at: a voice at least `AudioLevel.speechFloor` loud. Nil before any.
    public private(set) var lastSpeech: UInt64?

    public init() {}

    /// Adds the track's next buffer, in `CaptureStream.format`, and returns the pieces finished so far, oldest first.
    public mutating func add(_ captured: CapturedBuffer) -> [Piece] {
        let pcm = captured.buffer
        precondition(
            pcm.format.sampleRate == Self.sampleRate
                && pcm.format.commonFormat == .pcmFormatFloat32,
            "pieces are cut from CaptureStream.format buffers")
        let frames = Int(pcm.frameLength)
        defer { ready = [] }
        // ADR 0003 D204
        guard
            let start =
                captured.time.isHostTimeValid
                ? captured.time.hostTime
                : previousBuffer.map({ $0.start + Self.ticks($0.frames) })
        else { return ready }
        // ADR 0003 D197
        var offset =
            previousBuffer.map {
                Self.frames(from: start, to: $0.start + Self.ticks($0.frames - 1) + 1)
            } ?? 0
        guard offset < frames else { return ready }
        previousBuffer = (start, frames)
        while offset < frames {
            let time = start + Self.ticks(offset)
            let before = skips.count
            skips.removeAll { $0.end.map { $0 <= time } ?? false }
            if skips.count < before {
                close()
            }
            if let skip = skips.first(where: { $0.start <= time }) {
                close()
                offset = min(skip.end.map { Self.frames(from: start, to: $0) } ?? frames, frames)
                continue
            }
            let next =
                skips.map { Self.frames(from: start, to: $0.start) }.min()
                ?? frames
            let count = min(next, frames) - offset
            let part = count == frames ? pcm : pcm.slice(from: offset, frames: count)
            if let part {
                append(part, at: time)
            }
            offset += count
        }
        return ready
    }

    // ADR 0003 D197
    /// Drops the track's audio from host time `start` until `keep(from:)`, as while the person dictates mid-call; the piece this closes comes out of the next `add` or `finish`.
    public mutating func skip(from start: UInt64) {
        guard !skips.contains(where: { $0.end == nil }) else { return }
        skips.append(Skip(start: start, end: nil))
        guard let span = spans.first(where: { $0.time(of: $0.endFrame - 1) >= start }) else {
            return
        }
        let kept = max(0, span.firstFrame + Self.frames(from: span.time, to: start) - trimmed)
        audio.removeLast(audio.count - kept)
        let whole = min(audio.count / Self.bucketFrames, levels.count)
        levels.removeLast(levels.count - whole)
        voiced.removeLast(voiced.count - whole)
        findVoices()
        close()
    }

    /// Keeps the track's audio again from host time `end`, after `skip(from:)`.
    public mutating func keep(from end: UInt64) {
        guard let index = skips.lastIndex(where: { $0.end == nil }) else { return }
        skips[index].end = max(end, skips[index].start)
    }

    // ADR 0003 D206
    /// The earliest start of a piece still to come, or the end of the last accepted buffer when none is pending; nil before any audio.
    public var settled: UInt64? {
        ready.first?.start ?? spans.first?.time(of: trimmed)
            ?? previousBuffer.map { $0.start + Self.ticks($0.frames) }
    }

    /// Ends the track and returns what is still open, as a piece when it holds a voice.
    public mutating func finish() -> [Piece] {
        close()
        defer { ready = [] }
        return ready
    }

    private mutating func append(_ pcm: AVAudioPCMBuffer, at time: UInt64) {
        if let last = spans.last,
            time > last.time(of: last.endFrame) + Self.ticks(seconds: Self.gap)
        {
            close()
        }
        guard let channel = pcm.floatChannelData?[0] else { return }
        let first = trimmed + audio.count
        spans.append(Span(time: time, firstFrame: first, endFrame: first + Int(pcm.frameLength)))
        audio.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
        var speech = false
        for rms in bucketer.add(pcm) {
            speech = judge(rms) || speech
        }
        if speech {
            lastSpeech = time + Self.ticks(Int(pcm.frameLength))
        }
    }

    private mutating func judge(_ rms: Float) -> Bool {
        let decibels = AudioLevel.decibels(rms)
        noise.add(decibels)
        let isVoice = decibels >= noise.voiceThreshold
        let isSpeech = isVoice && decibels >= AudioLevel.speechFloor
        levels.append(rms)
        voiced.append(isVoice)
        let index = levels.count - 1
        if isVoice {
            firstVoice = firstVoice ?? index
            lastVoice = index
            voiceBuckets += 1
        }
        let pad = Self.buckets(Self.pad)
        guard let first = firstVoice else {
            dropFront(levels.count - pad)
            return isSpeech
        }
        if index - lastVoice >= Self.buckets(Self.pause),
            voiceBuckets >= Self.buckets(Self.speech)
        {
            emit(through: lastVoice + 1 + pad)
            dropFront(levels.count - pad)
        } else if levels.count >= Self.buckets(Self.longest) {
            cutAtLongestPause(after: first)
        }
        return isSpeech
    }

    // ADR 0003 D198
    private mutating func cutAtLongestPause(after first: Int) {
        var longest: (start: Int, length: Int)?
        var run: Int?
        for index in (first + 1)..<levels.count {
            guard !voiced[index] else {
                run = nil
                continue
            }
            let start = run ?? index
            run = start
            if index - start + 1 >= longest?.length ?? 0 {
                longest = (start, index - start + 1)
            }
        }
        let pad = Self.buckets(Self.pad)
        let (end, next): (Int, Int) =
            if let longest {
                longest.length >= 2 * pad
                    ? (longest.start + pad, longest.start + longest.length - pad)
                    : (longest.start + longest.length / 2, longest.start + longest.length / 2)
            } else {
                (levels.count, levels.count)
            }
        emit(through: end)
        dropFront(next)
    }

    private mutating func emit(through end: Int) {
        let count = min(max(end, 0), levels.count)
        let samples = Array(audio[..<min(count * Self.bucketFrames, audio.count)])
        // ADR 0003 D199
        guard let first = spans.first, !samples.isEmpty,
            AudioLevel.loudestWindow(of: samples, sampleRate: Self.sampleRate)
                >= AudioLevel.speechFloor
        else { return }
        var power: Float = 0
        var heard = 0
        for index in 0..<count where voiced[index] {
            power += levels[index] * levels[index]
            heard += 1
        }
        let peak = samples.reduce(Float(0)) { max($0, $1.magnitude) }
        let rms = heard > 0 ? (power / Float(heard)).squareRoot() : 0
        ready.append(
            Piece(
                samples: samples, start: first.time(of: trimmed),
                level: AudioLevel(peak: peak, rms: rms)))
    }

    private mutating func dropFront(_ count: Int) {
        guard count > 0 else { return }
        let samples = min(count * Self.bucketFrames, audio.count)
        audio.removeFirst(samples)
        levels.removeFirst(min(count, levels.count))
        voiced.removeFirst(min(count, voiced.count))
        trimmed += samples
        spans.removeAll { $0.endFrame <= trimmed }
        findVoices()
    }

    private mutating func findVoices() {
        firstVoice = voiced.firstIndex(of: true)
        lastVoice = voiced.lastIndex(of: true) ?? 0
        voiceBuckets = voiced.count(where: { $0 })
    }

    private mutating func close() {
        let partial = audio.suffix(audio.count % Self.bucketFrames)
        if !partial.isEmpty {
            let power = partial.reduce(Float(0)) { $0 + $1 * $1 }
            let rms = (power / Float(partial.count)).squareRoot()
            levels.append(rms)
            voiced.append(AudioLevel.decibels(rms) >= noise.voiceThreshold)
            findVoices()
        }
        if firstVoice != nil {
            emit(through: lastVoice + 1 + Self.buckets(Self.pad))
        }
        audio = []
        levels = []
        voiced = []
        firstVoice = nil
        lastVoice = 0
        voiceBuckets = 0
        spans = []
        trimmed = 0
        bucketer = LevelBucketer(duration: Self.bucket)
    }

    private static func buckets(_ seconds: Double) -> Int {
        Int((seconds / bucket).rounded())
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
