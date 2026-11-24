import Darwin

// ADR 0005 D254
/// Where a request to an app's Accessibility runs.
public enum AccessibilityRequests {
    /// Runs request, which asks the app pid through Accessibility: off the main thread for another app, which answers at its own pace; on the main actor for this process, whose own elements the system answers on the calling thread, or for an app the caller cannot name.
    public static func ask<T: Sendable>(_ pid: pid_t?, _ request: @Sendable () -> T) async -> T {
        guard let pid, pid != getpid() else { return await MainActor.run { request() } }
        return await elsewhere(request)
    }

    @concurrent private static func elsewhere<T: Sendable>(_ request: @Sendable () -> T) async -> T
    {
        request()
    }
}
