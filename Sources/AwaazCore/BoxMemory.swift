import Foundation

/// The text box each app's takes go into, learned from successful pastes: per app, up to
/// `perApp` boxes with how often a take landed in each. A box is trusted once it has
/// `trustedAfter` pastes, so one stray paste into a search field teaches nothing.
public struct BoxMemory: Sendable, Equatable, Codable {
    /// One remembered box of one app.
    public struct Box: Sendable, Equatable, Codable {
        public var print: BoxPrint
        public var pastes: Int
        public var lastUsed: Date

        public init(print: BoxPrint, pastes: Int, lastUsed: Date) {
            self.print = print
            self.pastes = pastes
            self.lastUsed = lastUsed
        }
    }

    /// An app's boxes, most used first.
    public private(set) var boxes: [String: [Box]]
    /// The app names, for the Settings list.
    public private(set) var names: [String: String]

    /// How many boxes an app keeps; the least used goes when a new one comes.
    public static let perApp = 3
    /// How many pastes before a box is used to land a take.
    public static let trustedAfter = 3

    public init(boxes: [String: [Box]] = [:], names: [String: String] = [:]) {
        self.boxes = boxes
        self.names = names
    }

    /// Counts a paste into the box `print` in the app `bundleID`.
    public mutating func record(
        _ print: BoxPrint, app bundleID: String, name: String?, at date: Date
    ) {
        guard print.isDistinctive else { return }
        var list = boxes[bundleID] ?? []
        if let index = list.firstIndex(where: { $0.print.matches(print) }) {
            list[index].pastes += 1
            list[index].lastUsed = date
            // The latest description wins, so a placeholder that changed is kept current.
            list[index].print = print
        } else {
            list.append(Box(print: print, pastes: 1, lastUsed: date))
        }
        list.sort { ($0.pastes, $0.lastUsed) > ($1.pastes, $1.lastUsed) }
        boxes[bundleID] = Array(list.prefix(Self.perApp))
        if let name { names[bundleID] = name }
    }

    /// The boxes of `bundleID` trusted enough to land a take in, most used first.
    public func trusted(for bundleID: String) -> [BoxPrint] {
        (boxes[bundleID] ?? []).filter { $0.pastes >= Self.trustedAfter }.map(\.print)
    }

    /// The apps with a trusted box, for the Settings list: the app, its name and its most used
    /// box, the apps with the most pastes first.
    public var trustedApps: [(bundleID: String, name: String, box: Box)] {
        boxes.compactMap { bundleID, list in
            guard let top = list.first, top.pastes >= Self.trustedAfter else { return nil }
            return (bundleID, names[bundleID] ?? bundleID, top)
        }
        .sorted { ($0.box.pastes, $0.name) > ($1.box.pastes, $1.name) }
    }

    /// Forgets everything learned in `bundleID`.
    public mutating func forget(_ bundleID: String) {
        boxes[bundleID] = nil
        names[bundleID] = nil
    }

    /// The defaults key the memory was kept under before it moved into the store.
    public static let legacyDefaultsKey = "awaaz.landing.boxes"

    /// The memory left in `defaults` by an earlier build, if any.
    public static func legacy(in defaults: UserDefaults) -> BoxMemory? {
        guard let data = defaults.data(forKey: legacyDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(BoxMemory.self, from: data)
    }
}
