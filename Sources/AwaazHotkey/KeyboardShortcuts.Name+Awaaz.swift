import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Held during a take to skip rewriting and paste the transcript verbatim. No default.
    public static let rawMode = Self("rawMode")

    // ADR 0004 D85
    /// Removes the last text awaaz pasted, when it is still there.
    public static let undoLastTake = controlOption("undoLastTake", .z)

    // ADR 0004 D84
    /// Puts the last take's text on the clipboard.
    public static let copyLastTake = controlOption("copyLastTake", .c)

    // ADR 0004 D86
    /// Marks the moment in the meeting being recorded; registered only while one records.
    public static let markMeeting = controlOption("markMeeting", .m)

    private static func controlOption(_ name: String, _ key: KeyboardShortcuts.Key) -> Self {
        let isDev = Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
        return Self(
            name,
            initial: KeyboardShortcuts.Shortcut(
                key, modifiers: isDev ? [.control, .option, .shift] : [.control, .option]))
    }
}
