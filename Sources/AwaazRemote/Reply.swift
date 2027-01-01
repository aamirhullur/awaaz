/// A read's answer: its events go out one line each as the client reads them, and `done` ends it.
public struct Reply: Sendable, Equatable {
    // ADR 0015 D15
    static let pieceLimit = 16 * 1024

    /// The events in the order they are sent, `done` not included.
    public private(set) var events: [Event] = []

    /// Makes an empty answer.
    public init() {}

    /// Adds one event.
    public mutating func append(_ event: Event) {
        events.append(event)
    }

    /// Adds text as text events of at most 16 KiB each, cut only between characters.
    public mutating func append(text: String) {
        var piece = ""
        for character in text {
            if piece.utf8.count + character.utf8.count > Self.pieceLimit, !piece.isEmpty {
                events.append(.text(piece))
                piece = ""
            }
            piece.append(character)
        }
        if !piece.isEmpty { events.append(.text(piece)) }
    }
}
