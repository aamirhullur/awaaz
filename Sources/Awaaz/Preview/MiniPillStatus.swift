// ADR 0011 D225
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

    var title: String {
        switch self {
        case .ready: "Ready"
        case .listening: "Listening"
        case .writing: "Writing"
        case .paused: "Paused"
        case .needsPermissions: "Not ready"
        }
    }

    func hint(keyName: String, toggles: Bool) -> String {
        switch self {
        case .ready: toggles ? "Tap \(keyName)" : "Hold \(keyName)"
        case .listening: toggles ? "Tap \(keyName) to finish" : "Let go to finish"
        case .writing: "Almost there"
        case .paused: "Click to listen again"
        case .needsPermissions: "Click to grant access"
        }
    }

    var click: Click {
        switch self {
        case .ready: .pause
        case .paused: .resume
        case .needsPermissions: .grantPermissions
        case .listening, .writing: .none
        }
    }

    enum Click: Equatable {
        case pause
        case resume
        case grantPermissions
        case none
    }

    var traceStyle: TraceStyle {
        switch self {
        case .ready, .listening: .live
        case .writing: .draining
        case .paused, .needsPermissions: .resting
        }
    }
}
