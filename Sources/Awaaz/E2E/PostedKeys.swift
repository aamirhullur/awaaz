import Foundation

// ADR 0013 D53
nonisolated struct PostedKeys: Sendable, Equatable {
    enum Key: String, Sendable, CaseIterable {
        case press
        case release
        case escape
        // ADR 0013 D54
        case otherKey
    }

    // ADR 0013 D55
    struct Stroke: Sendable, Equatable {
        let key: Key
        let time: TimeInterval
    }

    let strokes: [Stroke]

    // ADR 0013 D56
    static let name = Notification.Name("\(E2EMode.bundleID).keys")

    init(_ strokes: [Stroke]) {
        self.strokes = strokes
    }

    // ADR 0013 D57
    var userInfo: [String: Any] {
        ["keys": strokes.map(\.key.rawValue), "times": strokes.map(\.time)]
    }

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
