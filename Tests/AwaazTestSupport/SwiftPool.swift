import Dispatch

// ADR 0012 D65
public var onSwiftPool: Bool {
    String(cString: __dispatch_queue_get_label(nil)).hasSuffix(".cooperative")
}
