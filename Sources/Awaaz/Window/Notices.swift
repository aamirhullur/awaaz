import Foundation

final class Notices {
    private var tokens: [any NSObjectProtocol] = []

    func hear(
        _ name: Notification.Name, of object: AnyObject, _ heard: @escaping @MainActor () -> Void
    ) {
        tokens.append(
            NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in
                MainActor.assumeIsolated { heard() }
            })
    }

    func stop() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens = []
    }

    isolated deinit { stop() }
}
