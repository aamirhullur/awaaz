import AppKit

// ADR 0006 D46
enum FrontChanges {
    static func stream() -> AsyncStream<Void> {
        let (changes, change) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let notices = Notices(in: NSWorkspace.shared.notificationCenter, queue: .main)
        notices.hear(NSWorkspace.didActivateApplicationNotification) { change.yield() }
        change.onTermination = { _ in withExtendedLifetime(notices) {} }
        return changes
    }
}
