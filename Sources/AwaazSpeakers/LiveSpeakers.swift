import Foundation

// ADR 0016 D25
/// The speaker numbers the meeting panel shows on call lines before the call ends, read from the running sort.
public struct LiveSpeakers: Sendable, Equatable {
    /// What one shown line reads.
    public struct Label: Sendable, Equatable {
        /// The line's speaker, numbered from 1 in the order voices first hold a line's label; nil when no window heard anyone over it.
        public let speaker: Int?
        /// Whether every window over the line has run: a held label never changes again.
        public let holds: Bool

        /// Creates a label.
        public init(speaker: Int?, holds: Bool) {
            self.speaker = speaker
            self.holds = holds
        }
    }

    private var numbers: [Int: Int] = [:]
    private var printed: [Int: Int] = [:]

    /// No line labelled yet.
    public init() {}

    /// The label of the line from `start` to `end` that showed `shown` before: a held label stays, and any other follows the voice its windows hear most until every window over the line has run.
    public mutating func label(
        from start: TimeInterval, to end: TimeInterval, shown: Label?, by live: LiveVoices
    ) -> Label? {
        if let shown, shown.holds { return shown }
        let holds = live.hasHeard(through: end)
        guard let voice = live.voice(from: start, to: end) else {
            return holds ? Label(speaker: nil, holds: true) : shown
        }
        let number = numbers[voice] ?? numbers.count + 1
        if holds { numbers[voice] = number }
        return Label(speaker: number, holds: holds)
    }

    // ADR 0016 D26
    /// The voiceprint, by index, that named the speaker numbered `speaker`; nil while none has.
    public func voiceprint(of speaker: Int) -> Int? {
        printed[speaker]
    }

    // ADR 0016 D26
    /// Names the speakers no voiceprint has named yet as `VoiceprintMatch.match(_:against:taken:)` names a call's voices, none by a voiceprint in `taken` or one already used; a speaker keeps its name for the rest of the call. Returns whether any was named.
    public mutating func name(
        by live: LiveVoices, against voiceprints: [[Float]], taken: Set<Int>
    ) -> Bool {
        let unnamed = numbers.filter {
            printed[$0.value] == nil && live.voices.indices.contains($0.key)
        }
        .sorted { $0.value < $1.value }
        guard !unnamed.isEmpty, !voiceprints.isEmpty else { return false }
        let matches = VoiceprintMatch.match(
            unnamed.map {
                (voice: live.voices[$0.key].embedding, speech: live.voices[$0.key].speech)
            },
            against: voiceprints, taken: taken.union(printed.values))
        var named = false
        for (speaker, match) in zip(unnamed, matches) {
            guard case .named(let index) = match else { continue }
            printed[speaker.value] = index
            named = true
        }
        return named
    }
}
