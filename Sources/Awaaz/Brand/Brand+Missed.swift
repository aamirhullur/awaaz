import AppKit
import SwiftUI

// Takes that did not land: the marker, the chip and the
// tick in the mock's warn color, and Paste again.

extension Brand.Color {
    /// A take that did not land: its marker on the row, its chip and its tick. The approved
    /// mock's warn, #A86A12 light and #E2B25A dark.
    static let missed = appearance(light: srgb(0xA86A12), dark: srgb(0xE2B25A))
}

extension Brand.Symbol {
    /// The marker beside Did not land.
    static let missed = "exclamationmark.circle"
    /// Paste again on a take that did not land.
    static let pasteAgain = "doc.on.clipboard"
    /// A take that landed with nothing focused: the pointer on a target, as smart landing does.
    static let landed = "cursorarrow.rays"
}

extension Brand.Timing {
    /// How long Paste again's caption stays under the take: long enough to read a sentence.
    static let pasteAgainNoteHold: Duration = .milliseconds(3000)
}
