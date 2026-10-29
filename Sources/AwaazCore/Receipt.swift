import Foundation

/// Proof of one insertion: where the text went and where the caret was left, for continuation.
public struct Receipt: Sendable, Equatable, Codable {
    /// The display name of the app that received the text.
    public var appName: String?
    /// The bundle identifier of the app that received the text.
    public var bundleID: String?
    /// The text that was inserted.
    public var text: String
    /// When the paste happened.
    public var insertedAt: Date
    /// The caret position right after the paste, when the field reported one.
    public var anchorCaret: Int?
    /// The process that owned the focused element at paste time, so a watch on the field can
    /// prove it holds the same app's element. Nil in receipts stored before it was recorded.
    public var pid: pid_t?

    /// Creates a receipt for one paste.
    public init(
        appName: String? = nil,
        bundleID: String? = nil,
        text: String,
        insertedAt: Date = .now,
        anchorCaret: Int? = nil,
        pid: pid_t? = nil
    ) {
        self.appName = appName
        self.bundleID = bundleID
        self.text = text
        self.insertedAt = insertedAt
        self.anchorCaret = anchorCaret
        self.pid = pid
    }
}
