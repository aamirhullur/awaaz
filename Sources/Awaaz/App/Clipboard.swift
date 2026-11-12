import AwaazInsert
import Foundation
import os

/// Where the window's Copy buttons put a take's text: the person's clipboard, or in an
/// `--e2e-carry` run a clipboard of its own, since that run is driven live on the person's Mac
/// and must never overwrite what they copied (2026-11-12).
enum Clipboard {
    /// The clipboard this launch copies to.
    static let shared: any PasteboardWriting =
        E2EMode.carries ? PrivateClipboard() : GeneralPasteboardWriter()

    /// Copies `text` as an ordinary copy, which clipboard managers keep.
    static func copy(_ text: String, to clipboard: any PasteboardWriting = shared) {
        do {
            try clipboard.write(
                PasteboardContents(items: [[PasteboardContents.stringType: Data(text.utf8)]]))
        } catch {
            Logger.app.error("copy to the clipboard failed: \(error)")
        }
    }
}
