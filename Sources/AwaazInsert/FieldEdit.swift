/// One contiguous edit to a field's text: `removed` UTF-16 units at `location` replaced by
/// `inserted` units.
struct FieldEdit: Sendable, Equatable {
    var location: Int
    var removed: Int
    var inserted: Int

    /// How far the edit moves the text after it.
    var delta: Int {
        inserted - removed
    }

    /// The end of the removed text, before the edit.
    var end: Int {
        location + removed
    }
}
