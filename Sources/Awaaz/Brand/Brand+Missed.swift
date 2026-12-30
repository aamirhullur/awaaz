import AppKit
import SwiftUI

extension Brand.Color {
    static let missed = appearance(light: srgb(0xA86A12), dark: srgb(0xE2B25A))
}

extension Brand.Symbol {
    static let missed = "exclamationmark.circle"
    static let cancelled = "xmark.circle"
    static let pasteAgain = "doc.on.clipboard"
    static let landed = "cursorarrow.rays"
}

extension Brand.Timing {
    // ADR 0011 D43
    static let pasteAgainNoteHold: Duration = .milliseconds(3000)
}
