import AwaazCore
import AwaazRemote
import Foundation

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
        case .fileUnreadable, .unsupportedAudio, .unsupportedLocale, .tooLong, .notFound, .stuck,
            .internal:
            self = .failed
        }
    }

    static func message(_ failure: TranscribeFailure, locale: String? = nil) -> String {
        switch failure {
        case .busy:
            "Awaaz is busy with a take, another request or the end of a meeting; try again when it ends."
        case .off: off(.hearFiles)
        case .modelsPreparing: "Awaaz is still preparing its models; try again shortly."
        case .cancelled: "Cancelled."
        case .stuck:
            "The speech engine in Awaaz got stuck; try again, and if it is still stuck, quit and reopen Awaaz."
        case .fileUnreadable: "Awaaz could not read the file it was sent."
        case .unsupportedAudio: "Awaaz cannot hear this kind of audio file."
        case .unsupportedLocale: "Awaaz cannot hear \(locale ?? "its own language") on this Mac."
        case .tooLong: "This file is longer than the 2 hours Awaaz hears in one request."
        case .notFound, .internal: "Awaaz could not hear the file."
        }
    }

    // ADR 0015 D18
    static func off(_ access: Access) -> String {
        "\(access.name) is off in Awaaz Settings, General, Other apps."
    }

    static func message(_ failure: TranscribeFailure, reading request: MeetingsRequest) -> String {
        switch (failure, request) {
        case (.notFound, .show(.id(let id), _)): "Awaaz has no meeting \(id.uuidString)."
        case (.notFound, _): "Awaaz has no meetings yet."
        case (.internal, _): "Awaaz could not read its meetings."
        case (.off, _): off(.readTakes)
        default: message(failure)
        }
    }

    static let takenBack =
        "A take or the end of a meeting in Awaaz needed the recognizer, so the request stopped; try again when it ends."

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

    static let olderApp = "The running Awaaz is older than this awaaz command; update Awaaz."

    static func message(refusingRead rejection: Rejection) -> String {
        switch rejection {
        case .unreadableLine: olderApp
        default: message(rejection)
        }
    }
}
