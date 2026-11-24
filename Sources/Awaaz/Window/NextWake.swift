import CoreFoundation

// ADR 0011 D166
enum NextWake {
    static func perform(_ action: @escaping () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.afterWaiting.rawValue, false, 0
        ) { _, _ in
            action()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
