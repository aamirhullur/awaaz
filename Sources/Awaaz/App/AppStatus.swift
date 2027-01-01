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

    var imageName: String { look.symbol }

    var label: String { look.label }

    var accessibilityLabel: String {
        self == .attention ? "awaaz, needs permissions" : "awaaz, \(label.lowercased())"
    }

    private var look: (symbol: String, label: String) {
        switch self {
        case .idle: (Brand.Symbol.menuBarIdle, "Idle")
        case .listening: (Brand.Symbol.menuBarListening, "Listening")
        case .writing: (Brand.Symbol.menuBarWriting, "Writing")
        case .paused: (Brand.Symbol.menuBarPaused, "Paused")
        case .attention: (Brand.Symbol.menuBarAttention, "Permissions needed")
        case .error: (Brand.Symbol.menuBarError, "Error")
        }
    }
}
