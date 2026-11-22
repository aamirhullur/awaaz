import AwaazInsert
import Darwin

enum PasteAction: Equatable, Sendable {
    case snapshot
    case write(PasteboardContents)
    case post(KeyStroke)
    case select(Range<Int>)
    case replaceSelection(String)
    case ownWrite(pid_t?)
}
