import Foundation

/// What the Meet extension has said about one call: who is on it, who spoke when, the person's mute, and whether they left.
public struct MeetSignals: Sendable, Equatable {
    /// One stretch of time Meet showed someone speaking; end is nil while it goes on.
    public struct Turn: Sendable, Equatable {
        /// The display name Meet showed.
        public let name: String
        /// When Meet showed them speaking.
        public let start: Date
        /// When they went quiet, or nil while they still speak.
        public var end: Date?

        /// Makes a turn.
        public init(name: String, start: Date, end: Date? = nil) {
            self.name = name
            self.start = start
            self.end = end
        }
    }

    // ADR 0017 D36
    /// The most turns one call keeps; past it, new turns are dropped.
    public static let turnLimit = 20_000

    /// The names on the call, sorted, the person included.
    public private(set) var roster: [String] = []
    /// Every name any roster or speaking mark of the call gave, sorted.
    public var everyone: [String] { seen.sorted() }
    private var seen: Set<String> = []
    /// The meeting code from the address, when it has one.
    public private(set) var code: String?
    /// Whether the person's microphone is muted, or nil before Meet said.
    public private(set) var muted: Bool?
    /// Every speaking turn, in the order the turns began.
    public private(set) var turns: [Turn] = []
    /// When the person left the call, or nil while they are on it.
    public private(set) var leftAt: Date?

    /// Makes an empty record for a call just joined.
    public init() {}

    /// Replaces the names on the call.
    public mutating func list(_ names: [String], code: String?) {
        guard leftAt == nil else { return }
        roster = Array(Set(names)).sorted()
        seen.formUnion(roster)
        if let code { self.code = code }
    }

    /// Notes that someone began speaking; ignored while their last turn is still open or already covers that time.
    public mutating func speaking(_ name: String, at start: Date) {
        guard leftAt == nil, turns.count < Self.turnLimit else { return }
        // ADR 0017 D38
        if let last = turns.last(where: { $0.name == name }) {
            guard let end = last.end, start > end else { return }
        }
        let index = turns.lastIndex { $0.start <= start }.map { $0 + 1 } ?? 0
        turns.insert(Turn(name: name, start: start), at: index)
        seen.insert(name)
    }

    /// Takes in what another connection to the same call recorded before it was known to be the same call.
    public mutating func merge(_ other: MeetSignals) {
        for turn in other.turns {
            speaking(turn.name, at: turn.start)
            if let end = turn.end { stopped(turn.name, at: end) }
        }
        if let muted = other.muted { mute(muted) }
        seen.formUnion(other.seen)
    }

    /// Ends that person's open turn; ignored without one, or with an end before its start.
    public mutating func stopped(_ name: String, at end: Date) {
        guard leftAt == nil, let index = turns.lastIndex(where: { $0.name == name }),
            turns[index].end == nil, end >= turns[index].start
        else { return }
        turns[index].end = end
    }

    /// Notes the person's microphone.
    public mutating func mute(_ value: Bool) {
        guard leftAt == nil else { return }
        muted = value
    }

    /// Notes that the person left, ending every open turn then; anything after is ignored.
    public mutating func leave(at time: Date) {
        guard leftAt == nil else { return }
        leftAt = time
        for index in turns.indices where turns[index].end == nil {
            turns[index].end = max(time, turns[index].start)
        }
    }
}
