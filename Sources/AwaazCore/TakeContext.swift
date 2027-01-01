import Foundation

/// What was on screen when the hotkey went down, captured once per take.
public struct TakeContext: Sendable, Equatable {
    public var appBundleID: String?
    public var appName: String?
    public var windowTitle: String?
    /// The focused element, copied from AwaazInsert as a value.
    public var focus: FocusSnapshot?
    public var selection: String?
    /// The focused field's text, when it could be read.
    public var fieldText: String?
    /// The clipboard text, only when it changed within the window before the take.
    public var clipboard: String?
    public var startedAt: Date

    public init(
        appBundleID: String? = nil,
        appName: String? = nil,
        windowTitle: String? = nil,
        focus: FocusSnapshot? = nil,
        selection: String? = nil,
        fieldText: String? = nil,
        clipboard: String? = nil,
        startedAt: Date = .now
    ) {
        self.appBundleID = appBundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.focus = focus
        self.selection = selection
        self.fieldText = fieldText
        self.clipboard = clipboard
        self.startedAt = startedAt
    }
}
