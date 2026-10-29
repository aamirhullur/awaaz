import AwaazInsert
import Darwin

/// One step the paster or the undoer took, recorded in order across the fakes.
enum PasteAction: Equatable, Sendable {
    case snapshot
    case write(PasteboardContents)
    case post(KeyStroke)
    case select(Range<Int>)
    case replaceSelection(String)
    case ownWrite(pid_t?)
}
