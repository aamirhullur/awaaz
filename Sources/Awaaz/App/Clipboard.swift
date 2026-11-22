import AwaazInsert
import Foundation
import os

// ADR 0013 D18
enum Clipboard {
    static let shared: any PasteboardWriting =
        E2EMode.carries ? PrivateClipboard() : GeneralPasteboardWriter()

    // ADR 0005 D3
    static func copy(_ text: String, to clipboard: any PasteboardWriting = shared) {
        do {
            try clipboard.write(
                PasteboardContents(items: [[PasteboardContents.stringType: Data(text.utf8)]]))
        } catch {
            Logger.app.error("copy to the clipboard failed: \(error)")
        }
    }
}
