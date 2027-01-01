import AppKit

final class Notices {
    private let center: NotificationCenter
    private let queue: OperationQueue?
    private var tokens: [any NSObjectProtocol] = []

    init(in center: NotificationCenter = .default, queue: OperationQueue? = nil) {
        self.center = center
        self.queue = queue
    }

    func hear(
        _ name: Notification.Name, of object: AnyObject? = nil,
        _ heard: @escaping @MainActor () -> Void
    ) {
        hear(name, of: object, reading: { _ in true }, { _ in heard() })
    }

    func hearApp(
        _ name: Notification.Name, _ heard: @escaping @MainActor (NSRunningApplication) -> Void
    ) {
        hear(
            name,
            reading: {
                $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            }, heard)
    }

    func hear<Value: Sendable>(
        _ name: Notification.Name, of object: AnyObject? = nil,
        reading read: @escaping @Sendable (Notification) -> Value?,
        _ heard: @escaping @MainActor (Value) -> Void
    ) {
        tokens.append(
            center.addObserver(forName: name, object: object, queue: queue) { note in
                guard let value = read(note) else { return }
                MainActor.assumeIsolated { heard(value) }
            })
    }

    func stop() {
        for token in tokens { center.removeObserver(token) }
        tokens = []
    }

    isolated deinit { stop() }
}
