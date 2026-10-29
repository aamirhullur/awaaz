import SwiftUI

/// Marks each word's run in the preview text with its index, so the renderer can give every
/// word its own opacity and color while the text is laid out once.
nonisolated struct PreviewWordIndex: TextAttribute {
    let index: Int
}
