import AwaazCore

/// A request that needs one of the person's switches, as the server asks the app to allow it.
public struct Ask: Sendable, Equatable {
    /// What the request does, without its content.
    public enum What: Sendable, Equatable, CaseIterable {
        case hearFile
        case listMeetings
        case readMeeting
        case meetCall

        /// The switch that lets other apps do this.
        public var access: Access {
            switch self {
            case .hearFile: .hearFiles
            case .listMeetings, .readMeeting: .readTakes
            case .meetCall: .meetNames
            }
        }
    }

    /// What the request does.
    public let what: What
    /// The name of the program that sent it, or nil when the socket cannot tell.
    public let caller: String?

    /// Makes an ask.
    public init(_ what: What, caller: String?) {
        self.what = what
        self.caller = caller
    }

    /// The switch that lets other apps make this request.
    public var access: Access { what.access }
}

extension MeetingsRequest {
    var what: Ask.What {
        switch self {
        case .list: .listMeetings
        case .show: .readMeeting
        }
    }
}
