import Foundation

/// One recorded call: when and where it was and how far along it is; its speakers and lines are read with it, and no audio is ever kept.
public struct MeetingRecord: Sendable, Equatable, Codable, Identifiable {
    /// How far along a meeting is.
    public enum State: String, Sendable, Codable {
        /// Its tracks are being heard into lines.
        case recording
        /// The call ended and its voices are being sorted into speakers.
        case sorting
        /// Every line is stored and its speakers are settled.
        case ready
        /// The app stopped while it was recording or sorting; the lines it had are kept.
        case interrupted

        /// Whether it is over: no line or speaker is still being written to it.
        public var isSettled: Bool {
            self != .recording && self != .sorting
        }
    }

    // ADR 0007 D115
    /// Why recording stopped on its own, when it did.
    public enum Ending: String, Sendable, Codable {
        /// No one spoke on either track for 15 minutes.
        case quiet
    }

    public var id: UUID
    /// When recording started; every time inside the meeting is seconds from here.
    public var startedAt: Date
    /// When recording stopped; nil while it records, or when the app stopped first.
    public var endedAt: Date?
    public var title: String?
    /// The call app.
    public var appBundleID: String?
    public var appName: String?
    public var state: State
    /// The locale its lines were heard in, such as en-US.
    public var locale: String
    /// Why recording stopped on its own; nil when the person or the call ended it.
    public var ending: Ending?

    /// Creates a record; a new meeting starts out recording.
    public init(
        id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil, title: String? = nil,
        appBundleID: String? = nil, appName: String? = nil, state: State = .recording,
        locale: String, ending: Ending? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.title = title
        self.appBundleID = appBundleID
        self.appName = appName
        self.state = state
        self.locale = locale
        self.ending = ending
    }
}
