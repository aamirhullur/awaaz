import AwaazRemote

enum Outcome: Int32 {
    case done = 0
    case failed = 1
    case usage = 2
    case notRunning = 3
    case off = 4
    case busy = 5
    case notReady = 6
    case cancelled = 130

    init(_ failure: TranscribeFailure) {
        switch failure {
        case .busy: self = .busy
        case .off: self = .off
        case .modelsPreparing: self = .notReady
        case .cancelled: self = .cancelled
        case .fileUnreadable, .unsupportedAudio, .unsupportedLocale, .tooLong, .internal:
            self = .failed
        }
    }

    static func message(_ failure: TranscribeFailure, locale: String? = nil) -> String {
        switch failure {
        case .busy: "Awaaz is busy with another take or request; try again when it ends."
        case .off: "Requests from other apps are off in Awaaz Settings."
        case .modelsPreparing: "Awaaz is still preparing its models; try again shortly."
        case .cancelled: "Cancelled."
        case .fileUnreadable: "Awaaz could not read the file it was sent."
        case .unsupportedAudio: "Awaaz cannot hear this kind of audio file."
        case .unsupportedLocale: "Awaaz cannot hear \(locale ?? "its own language") on this Mac."
        case .tooLong: "This file is longer than the 2 hours Awaaz hears in one request."
        case .internal: "Awaaz could not hear the file."
        }
    }

    static let takenBack =
        "A take in Awaaz needed the recognizer, so the request stopped; try again when it ends."

    static func message(_ rejection: Rejection) -> String {
        switch rejection {
        case .newerProtocol: "This awaaz command is newer than the running app; update Awaaz."
        case .unreadableLine, .lineTooLong, .noFile:
            "Awaaz and this awaaz command do not understand each other."
        }
    }

    static func message(reading rejection: Rejection) -> String {
        switch rejection {
        case .newerProtocol:
            "This awaaz command is older than the running app; use the awaaz inside Awaaz.app."
        case .unreadableLine, .lineTooLong, .noFile:
            "Awaaz and this awaaz command do not understand each other."
        }
    }
}
