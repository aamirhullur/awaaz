import Darwin
import Dispatch

// ADR 0012 D65
public var onSwiftPool: Bool {
    if String(cString: __dispatch_queue_get_label(nil)).hasSuffix(".cooperative") {
        return true
    }
    // ADR 0012 D76
    return pthread_main_np() == 0 && withUnsafeCurrentTask { $0 != nil }
}
