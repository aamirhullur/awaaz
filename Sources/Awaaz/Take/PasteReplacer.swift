import AwaazCore
import AwaazInsert
import Foundation
import os

// ADR 0005 D270
struct PasteReplacer {
    enum Outcome {
        case pasted(Receipt)
        case copied
        case lost
        case refused(UndoOutcome)
    }

    let paster: Paster
    let undoer: Undoer
    let fieldEditor: any FieldEditing
    let focus: any FocusReading

    func replace(_ receipt: Receipt, with text: String) async -> Outcome {
        let undo = await undoer.undoNamingField(receipt)
        guard undo.outcome == .undone, let deleted = undo.field else {
            Logger.app.notice("a paste was not replaced: its text could not be removed")
            return .refused(undo.outcome)
        }
        let fieldEditor = fieldEditor
        let focus = focus
        // ADR 0005 D254
        let read = await AccessibilityRequests.askFocused(deleted.pid) {
            () -> (isThere: Bool, focus: FocusSnapshot?) in
            let now = focus.snapshot()
            guard receipt.bundleID == fieldEditor.frontmostBundleID(),
                fieldEditor.focusedField()?.element == deleted
            else { return (false, nil) }
            return (true, now)
        }
        guard read.isThere, receipt.bundleID == fieldEditor.frontmostBundleID() else {
            Logger.app.notice("a replacement was left on the clipboard: the focus left its field")
            do {
                try paster.copy(text)
                return .copied
            } catch {
                Logger.app.error("a replacement could not be copied: \(error)")
                return .lost
            }
        }
        var place = read.focus
        place?.caret = receipt.anchorCaret.map { $0 - receipt.text.utf16.count }
        do {
            return .pasted(
                try paster.paste(
                    text,
                    context: TakeContext(
                        appBundleID: receipt.bundleID, appName: receipt.appName, focus: place)))
        } catch PasteFailure.pasteboardRejected {
            Logger.app.error("a replacement could not be pasted, the pasteboard refused it")
            return .lost
        } catch {
            Logger.app.error("a replacement could not be pasted, it is on the clipboard: \(error)")
            return .copied
        }
    }
}
