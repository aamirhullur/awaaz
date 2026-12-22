import AppKit
import AwaazCore
import Darwin

// ADR 0005 D254
/// Where a request to an app's Accessibility runs.
public enum AccessibilityRequests {
    // ADR 0005 D255
    @TaskLocal static var lookUpFocusedPID: @MainActor @Sendable () -> pid_t? = {
        AccessibilityStart.lookUpFocusedPID()
    }

    // ADR 0005 D257
    @TaskLocal static var mayHideFocus: Bool = {
        if #available(macOS 27.3, *) { true } else { false }
    }()

    /// Runs request, which asks the app pid through Accessibility and reads no focus: on a Dispatch queue for another app, which answers at its own pace (ADR 0012 D65); on the main actor for this process, whose own elements the system answers on the calling thread, or for an app the caller cannot name. Off the main actor it has no focused application, so it asks the main actor nothing first (ADR 0005 D255).
    public static func ask<T: Sendable>(
        _ pid: pid_t?, _ request: @escaping @Sendable () -> T
    ) async -> T {
        guard let pid, pid != getpid() else { return await MainActor.run { request() } }
        return await Blocking.run {
            AccessibilityStart.$focusedPID.withValue(nil) { request() }
        }
    }

    /// Runs request, which reads the focus, where `ask` would. Off the main actor the focused application is the one looked up on the main actor just before, so a read of the focus never asks Awaaz there (ADR 0005 D255); where macOS will not say, it is pid, the app in front (ADR 0005 D257).
    public static func askFocused<T: Sendable>(
        _ pid: pid_t?, _ request: @escaping @Sendable () -> T
    ) async -> T {
        guard let pid, pid != getpid() else { return await MainActor.run { request() } }
        let lookUp = lookUpFocusedPID
        let mayHideFocus = mayHideFocus
        let focused = await MainActor.run {
            lookUp() ?? (mayHideFocus && NSApp?.keyWindow == nil ? pid : nil)
        }
        return await Blocking.run {
            AccessibilityStart.$focusedPID.withValue(focused) { request() }
        }
    }
}
