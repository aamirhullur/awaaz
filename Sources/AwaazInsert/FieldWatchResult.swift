import Foundation

// ADR 0005 D226
/// What a watch on a pasted region saw by the time the person was done with it.
public struct FieldWatchResult: Sendable, Equatable {
    /// What told the watcher the person was done.
    public enum Ending: String, Sendable, Equatable {
        /// The field emptied, as a chat field does on send.
        case fieldEmptied
        /// The element was destroyed, as when a composer re-mounts.
        case elementDestroyed
        /// The next take started with focus in another element.
        case nextTake
        /// Nothing happened for a while, or the five minute limit came.
        case timedOut
    }

    /// The take whose paste was watched.
    public var take: UUID
    // ADR 0009 D174
    /// Shared by the results of every take pasted into the same element, which end together.
    public var message: UUID
    /// The bundle identifier of the app the text went to.
    public var bundleID: String?
    /// The display name of that app.
    public var appName: String?
    // ADR 0005 D225
    /// The region as read back right after the paste.
    public var pasted: String
    /// The region's last-known text.
    public var final: String
    // ADR 0009 D173
    /// Whether every edit inside the region came with the person's own key or mouse input in the second before it.
    public var isAllUser: Bool
    /// What ended the watch.
    public var ending: Ending
    /// When the paste happened.
    public var pastedAt: Date
    /// How long after the paste the region was last edited; nil when it never was.
    public var lastEditAfter: TimeInterval?
    /// How long after the paste the watch ended.
    public var endedAfter: TimeInterval
    /// The region's UTF-16 range in the field when the watch ended; nil when the field emptied or the element went away.
    public var range: Range<Int>?
    /// The process that owns the watched field; nil when it was not named.
    public var pid: pid_t?

    /// Whether anything inside the region changed.
    public var isEdited: Bool {
        lastEditAfter != nil
    }

    /// When the watch ended, as near as the paste's time and the watch's length tell.
    public var endedAt: Date {
        pastedAt.addingTimeInterval(endedAfter)
    }

    /// `message` defaults to one of the result's own, a message of one take.
    public init(
        take: UUID, message: UUID = UUID(), bundleID: String?, appName: String?, pasted: String,
        final: String, isAllUser: Bool, ending: Ending, pastedAt: Date,
        lastEditAfter: TimeInterval?, endedAfter: TimeInterval, range: Range<Int>? = nil,
        pid: pid_t? = nil
    ) {
        self.take = take
        self.message = message
        self.bundleID = bundleID
        self.appName = appName
        self.pasted = pasted
        self.final = final
        self.isAllUser = isAllUser
        self.ending = ending
        self.pastedAt = pastedAt
        self.lastEditAfter = lastEditAfter
        self.endedAfter = endedAfter
        self.range = range
        self.pid = pid
    }
}
