import Foundation

/// Proof of one insertion: where the text went and where the caret was left, for continuation.
public struct Receipt: Sendable, Equatable, Codable {
    public var appName: String?
    public var bundleID: String?
    public var text: String
    public var insertedAt: Date
    /// The caret position right after the paste, when the field reported one.
    public var anchorCaret: Int?
    // ADR 0005 D211
    /// The process that owned the focused element at paste time; nil in receipts stored before it was recorded.
    public var pid: pid_t?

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
