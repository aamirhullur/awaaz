import Foundation

/// One fix the person made to pasted words that was not yet enough to learn a rule from: the
/// evidence a second fix in another take adds to.
public struct PendingFix: Sendable, Hashable, Codable {
    /// The heard side, as `Replacement.key` gives it.
    public var heard: String
    /// The written side, exactly as the person typed it.
    public var written: String
    /// The take whose pasted words were fixed.
    public var takeID: UUID
    /// The app the fix was made in.
    public var appBundleID: String?
    public var appName: String?
    /// When the fix was made.
    public var at: Date

    /// Creates a pending fix, normalising the heard side.
    public init(
        heard: String, written: String, takeID: UUID, appBundleID: String? = nil,
        appName: String? = nil, at: Date = .now
    ) {
        self.heard = Replacement.key(heard)
        self.written = written
        self.takeID = takeID
        self.appBundleID = appBundleID
        self.appName = appName
        self.at = at
    }
}
