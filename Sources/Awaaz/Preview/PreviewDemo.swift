import Foundation

/// Sample states for reviewing the panel without a microphone: the debug menu item cycles through
/// them and `--preview-demo <state>` shows one at launch. `take` plays a whole take instead.
enum PreviewDemo: String, CaseIterable {
    case armed
    case listening
    case finalizing
    case writing
    case inserted
    case clipboard
    case timeout
    case nothingHeard = "nothing-heard"
    case error
    /// The notice of a learned word, the first ever, with the keys and the one-time lines.
    case learned
    /// The pill after its Undo, offering Put back.
    case unlearned
    /// The notice asking whether to remove a rule the person corrected.
    case misfire
    case take

    private static let committed =
        "Can we do Thursday instead? I have the doctor on Wednesday afternoon and"
    private static let volatile = "would rather not rush"
    private static let written =
        "Can we do Thursday instead? I have the doctor on Wednesday afternoon and would rather not rush it."
    private static let raw =
        "um can we do thursday instead i have the doctor on wednesday afternoon and would rather not rush it"
    private static let device = "MacBook Pro Microphone"
    private static let microphoneError = "Microphone unavailable. Check the microphone in Settings."

    /// Three seconds of speech-shaped levels as trace heights, for the static states.
    private static var levels: [Double] {
        (0..<38).map { index in
            let syllable = sin(Double(index) * 0.9) * sin(Double(index) * 0.23)
            return max(LevelHistory.silence, min(1, 0.35 + 0.6 * syllable))
        }
    }

    /// The states in cycle order; the whole take is not part of the cycle.
    static let cycle = allCases.filter { $0 != .take }

    /// The state after this one, wrapping around.
    var next: PreviewDemo {
        guard let index = Self.cycle.firstIndex(of: self) else { return .armed }
        return Self.cycle[(index + 1) % Self.cycle.count]
    }

    /// Puts the model into this state; the panel follows. `take` only arms it, since the whole
    /// take runs on a clock in `PreviewDemoTake`.
    func apply(to model: PreviewModel) {
        model.phase = .idle
        model.deviceName = Self.device
        model.isLocked = false
        model.isRawMode = false
        model.phase = .armed
        switch self {
        case .armed, .take:
            model.showLevels([])
        case .listening:
            model.showLevels(Self.levels)
            model.setTranscript(committed: Self.committed, volatile: Self.volatile)
            model.phase = .listening
        case .finalizing:
            model.showLevels(Self.levels)
            model.setTranscript(committed: Self.committed, volatile: Self.volatile)
            model.phase = .listening
            model.phase = .finalizing
        case .writing:
            model.showLevels(Self.levels)
            model.setTranscript(committed: Self.raw, volatile: "")
            model.phase = .finalizing
            model.phase = .writing
            model.write(Self.written, isFinal: true)
        case .inserted:
            model.setTranscript(committed: Self.written, volatile: "")
            model.phase = .inserted
        case .clipboard:
            model.setTranscript(committed: Self.written, volatile: "")
            model.phase = .clipboardFallback
        case .timeout:
            model.setTranscript(committed: Self.raw, volatile: "")
            model.phase = .writerTimedOut
        case .nothingHeard:
            model.phase = .nothingHeard
        case .error:
            model.phase = .error(Self.microphoneError)
        case .learned:
            model.phase = .notice(
                .added(
                    [PreviewNotice.Change(old: "Edne", new: "Aedne")], ownsKeys: true,
                    firstEver: true))
        case .unlearned:
            model.phase = .notice(.removed(puttingBack: "Edne"))
        case .misfire:
            model.phase = .notice(
                .misfire(written: "Aedne", rule: "Edne to Aedne, learned in Slack, 2 Oct"))
        }
    }
}
