import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Held during a take to skip rewriting and paste the transcript verbatim. No default.
    public static let rawMode = Self("rawMode")

    // ADR 0004 D85
    /// Removes the last text awaaz pasted, when it is still there.
    public static let undoLastTake = Self(
        "undoLastTake",
        initial: Shortcut(
            .z,
            modifiers: Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
                ? [.control, .option, .shift] : [.control, .option]))

    // ADR 0004 D84
    /// Puts the last take's text on the clipboard.
    public static let copyLastTake = Self(
        "copyLastTake",
        initial: Shortcut(
            .c,
            modifiers: Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
                ? [.control, .option, .shift] : [.control, .option]))

    // ADR 0004 D86
    /// Marks the moment in the meeting being recorded; registered only while one records.
    public static let markMeeting = Self(
        "markMeeting",
        initial: Shortcut(
            .m,
            modifiers: Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
                ? [.control, .option, .shift] : [.control, .option]))
}
