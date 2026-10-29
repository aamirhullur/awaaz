/// The characters on either side of the caret, or of the selection a paste would replace, read
/// just before the paste so the text can be spaced to fit where it lands.
public struct CaretSurroundings: Sendable, Equatable {
    /// How many UTF-16 units are read on each side: enough for a character outside the basic
    /// plane, which takes two.
    static let reach = 2

    /// The character just before; nil at the start of the field.
    public var before: Character?
    /// The character just after; nil at the end of the field.
    public var after: Character?

    /// Creates the surroundings of one caret.
    public init(before: Character? = nil, after: Character? = nil) {
        self.before = before
        self.after = after
    }

    /// Reads them from `field`. Nil when the field does not say where its caret is or a read
    /// fails, so the caller pastes as it would without them.
    static func read(from field: any WatchableField) -> CaretSurroundings? {
        guard let selection = field.selection(), let count = try? field.characterCount(),
            selection.lowerBound >= 0, selection.upperBound <= count
        else { return nil }
        let leading = max(selection.lowerBound - reach, 0)..<selection.lowerBound
        let trailing = selection.upperBound..<min(selection.upperBound + reach, count)
        do {
            // An empty range is never asked for: some apps fail the read rather than answer "".
            let before = leading.isEmpty ? "" : try field.string(in: leading)
            let after = trailing.isEmpty ? "" : try field.string(in: trailing)
            return CaretSurroundings(before: before.last, after: after.first)
        } catch {
            return nil
        }
    }
}
