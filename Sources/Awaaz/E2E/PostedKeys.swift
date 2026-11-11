import Foundation

/// What the end-to-end harness did with the push-to-talk key, in order: one distributed
/// notification carries a whole burst, so its keys reach the app's key reader together and in
/// the order they were posted, as a burst of real keys reaches the tap. Only an E2E run listens.
nonisolated struct PostedKeys: Sendable, Equatable {
    /// One thing the key or the keyboard did.
    enum Key: String, Sendable, CaseIterable {
        case press
        case release
        case escape
        /// An ordinary key, C, as a shortcut that starts with the hotkey's modifiers would press.
        case otherKey
    }

    /// A key at `time`, in seconds on the uptime clock, which the tap and lock windows measure.
    struct Stroke: Sendable, Equatable {
        let key: Key
        let time: TimeInterval
    }

    let strokes: [Stroke]

    /// The notification, under the E2E bundle's id so no other app hears it.
    static let name = Notification.Name("\(E2EMode.bundleID).keys")

    init(_ strokes: [Stroke]) {
        self.strokes = strokes
    }

    /// The notification's payload: property list types only, as distributed notifications
    /// carry nothing else.
    var userInfo: [String: Any] {
        ["keys": strokes.map(\.key.rawValue), "times": strokes.map(\.time)]
    }

    /// The keys a notification carries; nil for a payload that is not a whole burst.
    init?(userInfo: [AnyHashable: Any]?) {
        guard let keys = userInfo?["keys"] as? [String],
            let times = userInfo?["times"] as? [TimeInterval], keys.count == times.count,
            !keys.isEmpty
        else { return nil }
        var strokes: [Stroke] = []
        for (name, time) in zip(keys, times) {
            guard let key = Key(rawValue: name) else { return nil }
            strokes.append(Stroke(key: key, time: time))
        }
        self.strokes = strokes
    }
}
