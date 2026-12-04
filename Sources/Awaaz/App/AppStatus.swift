import AppKit

enum AppStatus: Equatable {
    case idle
    case listening
    case writing
    case paused
    case attention
    case error

    // ADR 0010 D22
    init(permissionsMissing: Bool, activity: TakeCoordinator.Activity, isPaused: Bool) {
        if permissionsMissing {
            self = .attention
            return
        }
        switch activity {
        case .listening: self = .listening
        case .writing: self = .writing
        case .error: self = .error
        case .idle: self = isPaused ? .paused : .idle
        }
    }

    var menuBarImage: NSImage {
        switch self {
        case .idle: MenuBarIcon.idle
        case .listening: MenuBarIcon.listening
        case .writing: MenuBarIcon.writing
        case .paused: MenuBarIcon.paused
        case .attention, .error: MenuBarIcon.symbol(named: imageName)
        }
    }

    var imageName: String {
        switch self {
        case .idle: Brand.Symbol.menuBarIdle
        case .listening: Brand.Symbol.menuBarListening
        case .writing: Brand.Symbol.menuBarWriting
        case .paused: Brand.Symbol.menuBarPaused
        case .attention: Brand.Symbol.menuBarAttention
        case .error: Brand.Symbol.menuBarError
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: "awaaz, idle"
        case .listening: "awaaz, listening"
        case .writing: "awaaz, writing"
        case .paused: "awaaz, paused"
        case .attention: "awaaz, needs permissions"
        case .error: "awaaz, error"
        }
    }

    var label: String {
        switch self {
        case .idle: "Idle"
        case .listening: "Listening"
        case .writing: "Writing"
        case .paused: "Paused"
        case .attention: "Permissions needed"
        case .error: "Error"
        }
    }
}
