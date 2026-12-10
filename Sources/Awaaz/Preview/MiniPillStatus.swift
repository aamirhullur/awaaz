// ADR 0011 D225
enum MiniPillStatus: Equatable {
    case ready
    case listening
    case writing
    case paused
    case needsPermissions
    // ADR 0011 D357
    case recording(call: String)

    init(
        isPaused: Bool, permissionsMissing: Bool, activity: TakeCoordinator.Activity,
        recording: MeetingCoordinator.Recording? = nil
    ) {
        switch activity {
        case .listening: self = .listening
        case .writing: self = .writing
        case .idle, .error:
            if let recording {
                self = .recording(call: recording.callTitle)
            } else if permissionsMissing {
                self = .needsPermissions
            } else {
                self = isPaused ? .paused : .ready
            }
        }
    }

    var title: String {
        switch self {
        case .ready: "Ready"
        case .listening: "Listening"
        case .writing: "Writing"
        case .paused: "Paused"
        case .needsPermissions: "Not ready"
        case .recording: "Recording"
        }
    }

    func hint(keyName: String, toggles: Bool) -> String {
        switch self {
        case .ready: toggles ? "Tap \(keyName)" : "Hold \(keyName)"
        case .listening: toggles ? "Tap \(keyName) to finish" : "Let go to finish"
        case .writing: "Almost there"
        case .paused: "Click to listen again"
        case .needsPermissions: "Click to grant access"
        case .recording(let call): call
        }
    }

    var click: Click {
        switch self {
        case .ready: .pause
        case .paused: .resume
        case .needsPermissions: .grantPermissions
        case .listening, .writing, .recording: .none
        }
    }

    enum Click: Equatable {
        case pause
        case resume
        case grantPermissions
        case none
    }

    var isRecording: Bool {
        if case .recording = self { true } else { false }
    }

    var traceStyle: TraceStyle {
        switch self {
        case .ready, .listening, .recording: .live
        case .writing: .draining
        case .paused, .needsPermissions: .resting
        }
    }
}
