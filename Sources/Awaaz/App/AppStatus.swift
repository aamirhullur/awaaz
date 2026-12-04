import SwiftUI

enum AppStatus: Equatable {
    case idle
    case listening
    case writing
    case paused
    case recording
    case attention
    case error

    // ADR 0010 D22
    init(
        permissionsMissing: Bool, activity: TakeCoordinator.Activity, isPaused: Bool,
        isRecording: Bool = false
    ) {
        if permissionsMissing {
            self = .attention
            return
        }
        switch activity {
        case .listening: self = .listening
        case .writing: self = .writing
        case .error: self = .error
        case .idle: self = isRecording ? .recording : isPaused ? .paused : .idle
        }
    }

    var image: Image {
        switch self {
        case .idle: Image(nsImage: MenuBarIcon.idle)
        case .listening: Image(nsImage: MenuBarIcon.listening)
        case .writing: Image(nsImage: MenuBarIcon.writing)
        case .paused: Image(nsImage: MenuBarIcon.paused)
        case .recording: Image(nsImage: MenuBarIcon.recording)
        case .attention: Image(systemName: Brand.Symbol.menuBarAttention)
        case .error: Image(systemName: Brand.Symbol.menuBarError)
        }
    }

    var imageName: String {
        switch self {
        case .idle: Brand.Symbol.menuBarIdle
        case .listening: Brand.Symbol.menuBarListening
        case .writing: Brand.Symbol.menuBarWriting
        case .paused: Brand.Symbol.menuBarPaused
        case .recording: Brand.Symbol.menuBarRecording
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
        case .recording: "awaaz, recording a call"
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
        case .recording: "Recording a call"
        case .attention: "Permissions needed"
        case .error: "Error"
        }
    }
}
