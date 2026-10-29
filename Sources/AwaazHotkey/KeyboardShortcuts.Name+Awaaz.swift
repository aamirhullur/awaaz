import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Held during a take to skip rewriting and paste the transcript verbatim. No default.
    public static let rawMode = Self("rawMode")

    /// Removes the last text awaaz pasted, when it is still there. Control Option Z by default;
    /// Control Option Shift Z in Awaaz Dev, so one press never undoes in both apps.
    public static let undoLastTake = Self(
        "undoLastTake",
        initial: Shortcut(
            .z,
            modifiers: Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
                ? [.control, .option, .shift] : [.control, .option]))

    /// Puts the last take's text on the clipboard. Control Option C by default; Control Option
    /// Shift C in Awaaz Dev, so one press never copies from both apps.
    public static let copyLastTake = Self(
        "copyLastTake",
        initial: Shortcut(
            .c,
            modifiers: Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
                ? [.control, .option, .shift] : [.control, .option]))
}
