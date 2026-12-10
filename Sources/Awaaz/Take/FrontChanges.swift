import AppKit

// ADR 0006 D46
final class FrontChanges: NSObject {
    private let change: AsyncStream<Void>.Continuation

    private init(_ change: AsyncStream<Void>.Continuation) {
        self.change = change
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    static func stream() -> AsyncStream<Void> {
        let (changes, change) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let watch = FrontChanges(change)
        change.onTermination = { _ in withExtendedLifetime(watch) {} }
        return changes
    }

    @objc private func activated() {
        change.yield()
    }
}
