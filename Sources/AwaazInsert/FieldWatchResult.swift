import Foundation

/// What a watch on a pasted region saw by the time the person was done with it. It carries the
/// region's text before and after, and nothing else from the field; it lives in memory only.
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
    /// Shared by the results of every take pasted into the same element, which end together:
    /// one message dictated in several takes.
    public var message: UUID
    /// The bundle identifier of the app the text went to.
    public var bundleID: String?
    /// The display name of that app.
    public var appName: String?
    /// The region as read back right after the paste. It can differ from the receipt's text in
    /// whitespace the app added and in the stand-ins `FieldText.normalized` folds.
    public var pasted: String
    /// The region's last-known text.
    public var final: String
    /// Whether every edit inside the region came with the person's own key or mouse input in the
    /// second before it. False means other software touched it, which rules out learning.
    public var isAllUser: Bool
    /// What ended the watch.
    public var ending: Ending
    /// When the paste happened.
    public var pastedAt: Date
    /// How long after the paste the region was last edited; nil when it never was.
    public var lastEditAfter: TimeInterval?
    /// How long after the paste the watch ended.
    public var endedAfter: TimeInterval
    /// The region's UTF-16 range in the field when the watch ended, so a word in it can be put
    /// back where it is; nil when the field emptied or the element went away.
    public var range: Range<Int>?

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
        lastEditAfter: TimeInterval?, endedAfter: TimeInterval, range: Range<Int>? = nil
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
    }
}
