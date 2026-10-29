import Foundation

/// What learning from fixes has done since it first did anything, for the Dictionary page's
/// health line: if undone, removed and reverted climb toward learned, it is guessing.
public struct LearnHealth: Sendable, Equatable {
    /// Rules learned, a new spelling of a learned rule's heard words included.
    public var learned = 0
    /// Learned rules undone from the notice or the Takes line.
    public var undone = 0
    /// Learned rules removed on the Dictionary page, which puts their pair on never learn.
    public var removed = 0
    /// Fixed words put back as they were heard, after an undo.
    public var putBack = 0
    /// Times a learned rule changed a take's text.
    public var fired = 0
    /// Times the person changed what a learned rule wrote back.
    public var reverted = 0
    /// When the first of these was counted; nil while learning has done nothing.
    public var since: Date?

    /// Creates counts; everything defaults to none.
    public init(
        learned: Int = 0, undone: Int = 0, removed: Int = 0, putBack: Int = 0, fired: Int = 0,
        reverted: Int = 0, since: Date? = nil
    ) {
        self.learned = learned
        self.undone = undone
        self.removed = removed
        self.putBack = putBack
        self.fired = fired
        self.reverted = reverted
        self.since = since
    }

    /// One count, as the store keeps it.
    enum Count: String, CaseIterable {
        case learned
        case undone
        case removed
        case putBack
        case fired
        case reverted
    }
}
