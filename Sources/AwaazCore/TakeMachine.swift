/// The pure take state machine: feed it events, perform the effects it returns.
public struct TakeMachine: Sendable, Equatable {
    /// The current phase.
    public private(set) var phase: TakePhase = .idle
    private let vocabulary: [String]
    private var raw = ""

    /// Creates an idle machine; `vocabulary` is handed to recognition at every hotkey down.
    public init(vocabulary: [String] = []) {
        self.vocabulary = vocabulary
    }

    /// The text to show for the current phase, so the app never pattern matches phases to display it.
    public var previewText: (committed: String, volatile: String) {
        switch phase {
        case .idle, .armed, .failed:
            ("", "")
        case .recording(_, _, let committed, let volatile):
            (committed, volatile)
        case .finalizing(_, _, let committed):
            (committed, "")
        case .shaping(_, _, let transcript):
            (transcript, "")
        case .inserting(_, _, let text), .storing(_, _, let text, _):
            (text, "")
        }
    }

    /// Applies `event` and returns the effects to perform, in order. An event that does not apply to the current phase changes nothing.
    public mutating func handle(_ event: TakeEvent) -> [TakeEffect] {
        switch (phase, event) {
        case (.idle, .escape):
            return []
        case (_, .escape):
            phase = .idle
            raw = ""
            return [.cancelAll, .hidePreview]
        case (_, .failed(let failure)):
            phase = .failed(failure)
            return [.cancelAll]
        // ADR 0001 D81
        case (.idle, .captureEnded), (.failed, .captureEnded):
            return []
        case (_, .captureEnded(let reason, heard: false)):
            return handle(.failed(.captureFailed(reason)))
        case (_, .captureEnded):
            return handle(.hotkeyUp)
        case (.idle, .hotkeyDown(let context, let mode)),
            (.failed, .hotkeyDown(let context, let mode)):
            phase = .armed(context, mode)
            raw = ""
            return [.showPreview, .startCapture, .startRecognition(vocabulary: vocabulary)]
        // ADR 0006 D46
        case (.armed, .contextRead(let context, let mode)):
            phase = .armed(context, mode)
            return []
        case (.recording(_, _, let committed, let volatile), .contextRead(let context, let mode)):
            phase = .recording(context, mode, committed: committed, volatile: volatile)
            return []
        case (.finalizing(_, _, let committed), .contextRead(let context, let mode)):
            phase = .finalizing(context, mode, committed: committed)
            return []
        case (.armed(let context, let mode), .transcript(let committed, let volatile)),
            (.recording(let context, let mode, _, _), .transcript(let committed, let volatile)):
            phase = .recording(context, mode, committed: committed, volatile: volatile)
            return []
        case (.armed(let context, let mode), .hotkeyUp):
            phase = .finalizing(context, mode, committed: "")
            return [.stopCapture, .finishRecognition]
        case (.recording(let context, let mode, let committed, _), .hotkeyUp):
            phase = .finalizing(context, mode, committed: committed)
            return [.stopCapture, .finishRecognition]
        case (.finalizing(let context, let mode, _), .transcriptFinished(let text)):
            guard !text.allSatisfy(\.isWhitespace) else {
                phase = .idle
                raw = ""
                return [.hidePreview]
            }
            raw = text
            phase = .shaping(context, mode, transcript: text)
            return [.shape(text, mode)]
        case (.shaping(let context, let mode, _), .shaped(let text)):
            // ADR 0001 D60
            guard !text.allSatisfy(\.isWhitespace) else {
                phase = .idle
                raw = ""
                return [.hidePreview]
            }
            phase = .inserting(context, mode, text: text)
            return [.insert(text, context)]
        // ADR 0008 D154
        case (.inserting(let context, let mode, _), .laidOut(let text)):
            phase = .inserting(context, mode, text: text)
            return []
        case (.inserting(let context, let mode, let text), .inserted(let receipt)):
            phase = .storing(context, mode, text: text, receipt: receipt)
            return [.store(text: text, raw: raw, context, receipt)]
        case (.storing, .stored):
            phase = .idle
            raw = ""
            return [.hidePreview]
        default:
            return []
        }
    }
}
