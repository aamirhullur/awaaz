/// The general pasteboard as the paster needs it: read everything, replace everything, and
/// tell whether someone else wrote in between.
public protocol PasteboardWriting: Sendable {
    /// The pasteboard's change count, which moves on every write.
    var changeCount: Int { get }
    /// A copy of every item and type currently on the pasteboard.
    func contents() -> PasteboardContents
    /// Clears the pasteboard and writes the contents; returns the new change count.
    @discardableResult
    func write(_ contents: PasteboardContents) throws -> Int
}
