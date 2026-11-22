/// The characters on either side of the caret, or of the selection a paste would replace, read
/// just before the paste so the text can be spaced to fit where it lands.
public struct CaretSurroundings: Sendable, Equatable {
    // ADR 0005 D59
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

    // ADR 0005 D60
    static func read(from field: any WatchableField) -> CaretSurroundings? {
        guard let selection = field.selection(), let count = try? field.characterCount(),
            selection.lowerBound >= 0, selection.upperBound <= count
        else { return nil }
        let leading = max(selection.lowerBound - reach, 0)..<selection.lowerBound
        let trailing = selection.upperBound..<min(selection.upperBound + reach, count)
        do {
            // ADR 0005 D61
            let before = leading.isEmpty ? "" : try field.string(in: leading)
            let after = trailing.isEmpty ? "" : try field.string(in: trailing)
            return CaretSurroundings(before: before.last, after: after.first)
        } catch {
            return nil
        }
    }
}
