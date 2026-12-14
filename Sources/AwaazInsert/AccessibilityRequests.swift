import AwaazCore
import Darwin

// ADR 0005 D254
/// Where a request to an app's Accessibility runs.
public enum AccessibilityRequests {
    /// Runs request, which asks the app pid through Accessibility: on a Dispatch queue for another app, which answers at its own pace (ADR 0012 D65); on the main actor for this process, whose own elements the system answers on the calling thread, or for an app the caller cannot name. Off the main actor the focused application is the one looked up on the main actor just before, so a read of the focus never asks Awaaz there (ADR 0005 D255).
    public static func ask<T: Sendable>(
        _ pid: pid_t?, _ request: @escaping @Sendable () -> T
    ) async -> T {
        guard let pid, pid != getpid() else { return await MainActor.run { request() } }
        let focused = await MainActor.run { AccessibilityStart.lookUpFocusedPID() }
        return await Blocking.run {
            AccessibilityStart.$focusedPID.withValue(focused) { request() }
        }
    }
}
