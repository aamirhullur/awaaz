/// What the mini pill at the bottom of the sidebar says: the same states the pill shows while
/// you speak, plus Paused and the permissions nudge. A take in flight wins over Paused, since
/// pausing only stops the next press.
enum MiniPillStatus: Equatable {
    case ready
    case listening
    case writing
    case paused
    case needsPermissions

    init(isPaused: Bool, permissionsMissing: Bool, activity: TakeCoordinator.Activity) {
        switch activity {
        case .listening: self = .listening
        case .writing: self = .writing
        case .idle, .error:
            if permissionsMissing {
                self = .needsPermissions
            } else {
                self = isPaused ? .paused : .ready
            }
        }
    }

    /// The first line.
    var title: String {
        switch self {
        case .ready: "Ready"
        case .listening: "Listening"
        case .writing: "Writing"
        case .paused: "Paused"
        case .needsPermissions: "Not ready"
        }
    }

    /// The second line, naming the hotkey as the settings have it, `Fn` or `Right Option`.
    func hint(keyName: String, toggles: Bool) -> String {
        switch self {
        case .ready: toggles ? "Tap \(keyName)" : "Hold \(keyName)"
        case .listening: toggles ? "Tap \(keyName) to finish" : "Let go to finish"
        case .writing: "Almost there"
        case .paused: "Click to listen again"
        case .needsPermissions: "Click to grant access"
        }
    }

    /// What a click does: Ready pauses, Paused resumes, the nudge opens the first launch
    /// window, and a take in flight ignores it.
    var click: Click {
        switch self {
        case .ready: .pause
        case .paused: .resume
        case .needsPermissions: .grantPermissions
        case .listening, .writing: .none
        }
    }

    /// A click's effect.
    enum Click: Equatable {
        case pause
        case resume
        case grantPermissions
        case none
    }

    /// The trace's look: amber while ready or live, at rest in grey otherwise.
    var traceStyle: TraceStyle {
        switch self {
        case .ready, .listening: .live
        case .writing: .draining
        case .paused, .needsPermissions: .resting
        }
    }
}
