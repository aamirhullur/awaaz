import SwiftUI

/// What the menu bar icon says about the app right now.
enum AppStatus: Equatable {
    case idle
    case listening
    case writing
    case paused
    case attention
    case error

    /// Missing permissions first, then a take in flight or its error, then Pause Listening: a
    /// take already listening or writing when the pause comes in still shows as one.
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

    /// The menu bar label: a template resource for the working states, an SF Symbol otherwise.
    var image: Image {
        switch self {
        case .idle: Image(nsImage: MenuBarIcon.idle)
        case .listening: Image(nsImage: MenuBarIcon.listening)
        case .writing: Image(nsImage: MenuBarIcon.writing)
        case .paused: Image(nsImage: MenuBarIcon.paused)
        case .attention: Image(systemName: Brand.Symbol.menuBarAttention)
        case .error: Image(systemName: Brand.Symbol.menuBarError)
        }
    }

    /// The name behind `image`: a template resource in the bundle, or an SF Symbol for
    /// attention and error.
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

    /// VoiceOver label for the menu bar extra.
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

    /// One-line status shown at the top of the menu until the menu gains its own strings.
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
