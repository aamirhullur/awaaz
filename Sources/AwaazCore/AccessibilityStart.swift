import ApplicationServices
import CoreGraphics
import Darwin

// ADR 0005 D255
/// Where every Accessibility request starts. The system answers a request to Awaaz's own elements in this process, on the calling thread, and Awaaz's windows trap there off the main thread; so off the main thread a request starts only at another app's element, named by its process, and never at the system-wide element, which answers for Awaaz whenever one of its windows holds the keys.
public enum AccessibilityStart {
    static let messagingTimeout: Float = 0.2

    /// The focused application's process as the main thread looked it up for the request running now (AccessibilityRequests); nil outside one.
    @TaskLocal public static var focusedPID: pid_t?

    /// The application element of pid; nil for Awaaz's own off the main thread.
    public static func app(_ pid: pid_t) -> AXUIElement? {
        guard pid > 0, pid != getpid() || pthread_main_np() != 0 else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        return app
    }

    /// The focused application: the system-wide element's on the main thread; off it, the one the main thread looked up for this request, never Awaaz.
    public static func focusedApp() -> AXUIElement? {
        guard pthread_main_np() != 0 else { return focusedPID.flatMap(app) }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        guard let focused = element(system, kAXFocusedApplicationAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(focused, messagingTimeout)
        return focused
    }

    /// The attribute `name` of `element`, nil when the app does not answer or has none.
    public static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    /// The attribute `name` of `element` as another element, nil when it is not one.
    public static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        // ADR 0005 D44
        // ADR 0006 D16
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// The focused application's process. AccessibilityRequests calls it on the main actor, where the system-wide element is asked and a request that Awaaz answers is safe.
    public static func lookUpFocusedPID() -> pid_t? {
        guard let focused = focusedApp() else { return nil }
        var pid: pid_t = 0
        return AXUIElementGetPid(focused, &pid) == .success ? pid : nil
    }

    // ADR 0005 D236
    /// The visible element at point, in Accessibility coordinates, whichever app shows it. The one request off the main thread that cannot name its app first, since only the system-wide hit test answers with what is visible (ADR 0005 D237): its caller checks on the main actor that no Awaaz window covers point (`OwnWindows`), and off the main thread a hit on Awaaz is dropped before anything asks it more.
    public static func element(at point: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        var hit: AXUIElement?
        guard
            AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit)
                == .success,
            let hit
        else { return nil }
        return elsewhere(hit)
    }

    // ADR 0005 D255
    static func elsewhere(_ hit: AXUIElement) -> AXUIElement? {
        guard pthread_main_np() == 0 else { return hit }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid != getpid() else { return nil }
        return hit
    }
}
