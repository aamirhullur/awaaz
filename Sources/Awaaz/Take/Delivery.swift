import AwaazCore

/// Where a take's text went at insert time, which picks the state the take ends on.
enum Delivery: Equatable {
    /// Pasted into the focused field.
    case pasted
    /// Pasted into a field found with nothing focused: under the pointer, or the app's usual box.
    case landed(Landing)
    /// On the clipboard and carried: the next click into a text field drops it there.
    case carried

    /// How the take landed with nothing focused, for its line in Takes.
    var landing: Landing? {
        if case .landed(let landing) = self { landing } else { nil }
    }
    /// Left on the clipboard: there was no safe field to paste into, or the paste failed.
    case clipboard
    /// Neither pasted nor copied, because the focused field is a password field.
    case refused
    /// Neither pasted nor copied, because the pasteboard refused the text; what was on it before
    /// is put back.
    case rejected
    /// Neither pasted nor copied, because pasting is off in Awaaz Dev's lab: the take is heard
    /// and stored beside another dictation app that pastes the same speech, to compare them.
    case held
}
