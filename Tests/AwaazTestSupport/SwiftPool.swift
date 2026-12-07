import Dispatch

// ADR 0012 D65
/// Whether the caller runs on a thread of the Swift concurrency pool, which never adds a thread
/// for one that waits: a fake that holds such a thread until a test releases it can leave no
/// thread to run that test.
public var onSwiftPool: Bool {
    String(cString: __dispatch_queue_get_label(nil)).hasSuffix(".cooperative")
}
